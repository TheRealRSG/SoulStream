import Foundation
import OSLog

/// Holds the SoulSync Flask session cookie (`soulsync_session`) for one host.
/// Login, launch-PIN unlock, step-up, and `@admin_only` calls go through this actor.
actor SoulSyncSessionManager {
    static let cookieName = "soulsync_session"

    private var baseURL: URL?
    private var extraHeaders: [String: String] = [:]
    private var credentials: SoulSyncLoginCredentials?
    private var signedInProfile: SoulSyncSignedInProfile?
    private let cookieStorage: HTTPCookieStorage
    private let session: URLSession
    private var reloginInFlight = false
    /// Last captured `soulsync_session` value. Used when `cookies(for:)` misses
    /// an `http://IP:port` host or the jar drops the cookie.
    private var capturedSessionValue: String?

    init(session: URLSession? = nil, cookieStorage: HTTPCookieStorage? = nil) {
        if let session, let cookieStorage {
            self.session = session
            self.cookieStorage = cookieStorage
        } else if let session {
            self.session = session
            self.cookieStorage = session.configuration.httpCookieStorage
                ?? URLSessionConfiguration.ephemeral.httpCookieStorage
                ?? HTTPCookieStorage.shared
        } else {
            let storage = cookieStorage ?? URLSessionConfiguration.ephemeral.httpCookieStorage ?? HTTPCookieStorage.shared
            storage.cookieAcceptPolicy = .always
            let config = URLSessionConfiguration.ephemeral
            config.httpCookieStorage = storage
            config.httpCookieAcceptPolicy = .always
            config.httpShouldSetCookies = true
            config.timeoutIntervalForRequest = SoulSyncClient.requestTimeout
            self.cookieStorage = storage
            self.session = URLSession(configuration: config)
        }
        self.cookieStorage.cookieAcceptPolicy = .always
    }

    var urlSession: URLSession { session }

    func configure(baseURL: URL, headers: [String: String], credentials: SoulSyncLoginCredentials?) {
        if self.baseURL != baseURL {
            clearCookies()
            signedInProfile = nil
        }
        cookieStorage.cookieAcceptPolicy = .always
        self.baseURL = baseURL
        self.extraHeaders = headers
        self.credentials = credentials
    }

    func updateCredentials(_ credentials: SoulSyncLoginCredentials?) {
        self.credentials = credentials
    }

    func currentProfile() -> SoulSyncSignedInProfile? {
        signedInProfile
    }

    func hasSessionCookie() -> Bool {
        sessionCookieValue() != nil
    }

    func hasLoginMaterial() -> Bool {
        if hasSessionCookie() { return true }
        guard let credentials else { return false }
        return !credentials.password.isEmpty || !credentials.launchPIN.isEmpty
    }

    func cookieHeader() -> String? {
        if let cookie = sessionCookie() {
            return "\(cookie.name)=\(cookie.value)"
        }
        if let capturedSessionValue, !capturedSessionValue.isEmpty {
            return "\(Self.cookieName)=\(capturedSessionValue)"
        }
        return nil
    }

    func sessionCookieValue() -> String? {
        if let cookie = sessionCookie() { return cookie.value }
        if let capturedSessionValue, !capturedSessionValue.isEmpty { return capturedSessionValue }
        return nil
    }

    /// Reinstall a previously captured Flask session cookie for the current host.
    func restoreSessionCookie(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let baseURL, let host = baseURL.host, !host.isEmpty else { return }
        capturedSessionValue = trimmed
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: Self.cookieName,
            .value: trimmed,
            .domain: host,
            .path: "/",
            .originURL: baseURL
        ]
        if baseURL.scheme?.lowercased() == "https" {
            properties[.secure] = "TRUE"
        }
        if let cookie = HTTPCookie(properties: properties) {
            cookieStorage.setCookie(cookie)
        }
    }

    func probe() async throws -> SoulSyncAuthProbe {
        let (data, http) = try await sendRaw(path: "/api/profiles/current", method: "GET", body: nil, attachCookie: true)
        if let current = try? JSONDecoder().decode(SoulSyncCurrentProfileResponse.self, from: data) {
            if current.loginRequired {
                return .loginRequired
            }
            if current.launchPINRequired {
                return .launchPINRequired
            }
            if current.success, let profile = current.profile {
                let signed = SoulSyncSignedInProfile(id: profile.id, name: profile.name, isAdmin: profile.isAdmin)
                signedInProfile = signed
                return .signedIn(signed)
            }
        }
        if let flags = Self.sessionFlags(from: data) {
            if flags.locked { return .launchPINRequired }
            if flags.loginRequired || flags.signedOut { return .loginRequired }
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            if SoulSyncRouteAuth.isSessionExpired(statusCode: http.statusCode, data: data) {
                if credentials?.launchPIN.isEmpty == false, credentials?.username.isEmpty != false {
                    return .launchPINRequired
                }
                return .loginRequired
            }
        }
        return .open
    }

    /// Cheap authenticated probe used by launch, foreground, Requests, and admin actions.
    func checkHealth() async -> SoulSyncSessionHealth {
        do {
            let (data, http) = try await sendRaw(path: "/api/profiles/current", method: "GET", body: nil, attachCookie: true)
            return classifyHealth(data: data, statusCode: http.statusCode)
        } catch let error as SoulSyncError {
            switch error {
            case .offline, .transport, .cancelled:
                return .unreachable
            default:
                return .unreachable
            }
        } catch {
            return .unreachable
        }
    }

    func classifyHealth(data: Data, statusCode: Int) -> SoulSyncSessionHealth {
        if let current = try? JSONDecoder().decode(SoulSyncCurrentProfileResponse.self, from: data) {
            if current.loginMode || current.loginRequired || current.launchPINRequired {
                if current.launchPINRequired {
                    return cookieMissingOrInvalid(.locked)
                }
                if current.loginRequired {
                    return cookieMissingOrInvalid(.loginRequired)
                }
            }
            if current.success, current.profile != nil, !current.loginRequired, !current.launchPINRequired {
                if hasSessionCookie() {
                    return .valid
                }
                if current.loginMode {
                    return .expired(.missingCookie)
                }
                return .valid
            }
        }
        if let flags = Self.sessionFlags(from: data) {
            if flags.signedOut { return cookieMissingOrInvalid(.signedOut) }
            if flags.locked { return cookieMissingOrInvalid(.locked) }
            if flags.loginRequired { return cookieMissingOrInvalid(.loginRequired) }
        }
        if SoulSyncRouteAuth.isSessionExpired(statusCode: statusCode, data: data) {
            return cookieMissingOrInvalid(.loginRequired)
        }
        if (200...299).contains(statusCode) {
            return hasSessionCookie() ? .valid : .notRequired
        }
        return .notRequired
    }

    func hasStoredLoginSecret() -> Bool {
        guard let credentials else { return false }
        return !credentials.password.isEmpty || !credentials.launchPIN.isEmpty
    }

    func storedUsername() -> String {
        credentials?.username ?? ""
    }

    func stepUpNeeded() async -> Bool {
        do {
            let (statusData, statusHTTP) = try await sendRaw(path: "/api/auth/reauth", method: "GET", body: nil, attachCookie: true)
            if (200...299).contains(statusHTTP.statusCode),
               let status = try? JSONDecoder().decode(SoulSyncReauthStatus.self, from: statusData) {
                return status.needed && !status.fresh
            }
            return SoulSyncRouteAuth.isReauthRequired(statusCode: statusHTTP.statusCode, data: statusData)
        } catch {
            return false
        }
    }

    private func cookieMissingOrInvalid(_ reason: SoulSyncReauthReason) -> SoulSyncSessionHealth {
        if !hasSessionCookie(), reason == .loginRequired {
            return .expired(.missingCookie)
        }
        return .expired(reason)
    }

    private struct ProbeFlags {
        var loginRequired = false
        var locked = false
        var signedOut = false
    }

    private static func sessionFlags(from data: Data) -> ProbeFlags? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var flags = ProbeFlags()
        flags.loginRequired = object["login_required"] as? Bool ?? false
        flags.locked = object["launch_pin_required"] as? Bool ?? false
        flags.signedOut = object["signed_out"] as? Bool ?? false
        if let error = object["error"] as? String {
            if error == "login_required" { flags.loginRequired = true }
            if error == "locked" { flags.locked = true }
            if error == "signed_out" { flags.signedOut = true }
        }
        if flags.loginRequired || flags.locked || flags.signedOut {
            return flags
        }
        return nil
    }

    @discardableResult
    func signIn(username: String, password: String, launchPIN: String) async throws -> SoulSyncSignedInProfile {
        let trimmedUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        credentials = SoulSyncLoginCredentials(username: trimmedUser, password: password, launchPIN: launchPIN)

        let probe = try await probe()
        switch probe {
        case .signedIn(let profile):
            if !launchPIN.isEmpty {
                try await verifyLaunchPIN(launchPIN)
            }
            return try await refreshProfile() ?? profile
        case .loginRequired:
            guard !trimmedUser.isEmpty, !password.isEmpty else {
                throw SoulSyncError.api(code: "LOGIN_REQUIRED", message: "Username and password required")
            }
            try await performLogin(username: trimmedUser, password: password)
        case .launchPINRequired:
            guard !launchPIN.isEmpty else {
                throw SoulSyncError.api(code: "PIN_REQUIRED", message: "PIN required")
            }
            try await verifyLaunchPIN(launchPIN)
            if !trimmedUser.isEmpty, !password.isEmpty {
                let afterPIN = try await self.probe()
                if case .loginRequired = afterPIN {
                    try await performLogin(username: trimmedUser, password: password)
                }
            }
        case .open:
            if !trimmedUser.isEmpty, !password.isEmpty {
                try await performLogin(username: trimmedUser, password: password)
            } else if !launchPIN.isEmpty {
                try await verifyLaunchPIN(launchPIN)
            }
        }

        if !launchPIN.isEmpty {
            let after = try await self.probe()
            if case .launchPINRequired = after {
                try await verifyLaunchPIN(launchPIN)
            }
        }

        try await ensureProfileSelected(username: trimmedUser, password: password, launchPIN: launchPIN)
        let profile = try await refreshProfile()
            ?? SoulSyncSignedInProfile(id: 1, name: trimmedUser.isEmpty ? "Admin" : trimmedUser, isAdmin: true)
        guard hasSessionCookie() else {
            throw SoulSyncError.api(
                code: "SESSION_COOKIE",
                message: "SoulSync signed in, but the session cookie was not stored. Try signing in again."
            )
        }
        signedInProfile = profile
        return profile
    }

    func ensureSignedIn() async throws {
        if let profile = try await refreshProfile() {
            signedInProfile = profile
            return
        }
        try await relogin()
    }

    func relogin() async throws {
        guard let credentials else {
            throw SoulSyncError.api(code: "LOGIN_REQUIRED", message: "Sign in to SoulSync to continue.")
        }
        if reloginInFlight {
            throw SoulSyncError.api(code: "LOGIN_REQUIRED", message: "Sign in to SoulSync to continue.")
        }
        reloginInFlight = true
        defer { reloginInFlight = false }
        clearCookies()
        signedInProfile = nil
        _ = try await signIn(username: credentials.username, password: credentials.password, launchPIN: credentials.launchPIN)
    }

    func confirmStepUp() async throws {
        let (statusData, statusHTTP) = try await sendRaw(path: "/api/auth/reauth", method: "GET", body: nil, attachCookie: true)
        if (200...299).contains(statusHTTP.statusCode),
           let status = try? JSONDecoder().decode(SoulSyncReauthStatus.self, from: statusData),
           status.fresh || !status.needed {
            return
        }

        guard let credentials else {
            throw SoulSyncError.api(code: "reauth_required", message: "Confirm it's you to do this.")
        }

        var body = SoulSyncReauthRequest(password: nil, pin: nil)
        if !credentials.password.isEmpty {
            body = SoulSyncReauthRequest(password: credentials.password, pin: nil)
        } else if !credentials.launchPIN.isEmpty {
            body = SoulSyncReauthRequest(password: nil, pin: credentials.launchPIN)
        } else {
            return
        }

        let encoded = try JSONEncoder().encode(body)
        let (data, http) = try await sendRaw(path: "/api/auth/reauth", method: "POST", body: encoded, attachCookie: true)
        if (200...299).contains(http.statusCode) { return }
        throw Self.error(from: data, statusCode: http.statusCode, fallback: "That isn't right.")
    }

    func createAdminAPIKey(label: String) async throws -> SoulSyncCreatedAPIKey {
        try await ensureSignedIn()
        try await confirmStepUp()
        let payload = SoulSyncAPIKeyCreateRequest(label: label, scope: "admin")
        let encoded = try JSONEncoder().encode(payload)
        var (data, http) = try await sendRaw(
            path: "/api/v1/api-keys-internal/generate",
            method: "POST",
            body: encoded,
            attachCookie: true
        )
        if SoulSyncRouteAuth.isReauthRequired(statusCode: http.statusCode, data: data) {
            try await confirmStepUp()
            (data, http) = try await sendRaw(
                path: "/api/v1/api-keys-internal/generate",
                method: "POST",
                body: encoded,
                attachCookie: true
            )
        }
        guard (200...299).contains(http.statusCode) else {
            throw Self.error(from: data, statusCode: http.statusCode, fallback: "Couldn't create a SoulSync API key.")
        }
        return try SoulSyncCreatedAPIKey.decode(from: data)
    }

    func signOut() async {
        _ = try? await sendRaw(path: "/api/auth/logout", method: "POST", body: Data("{}".utf8), attachCookie: true)
        clearCookies()
        signedInProfile = nil
        capturedSessionValue = nil
        if var credentials {
            credentials.password = ""
            credentials.launchPIN = ""
            self.credentials = credentials
        }
    }

    func clearCookies() {
        capturedSessionValue = nil
        guard let baseURL else {
            cookieStorage.cookies?.forEach { cookieStorage.deleteCookie($0) }
            return
        }
        let cookies = cookiesMatching(baseURL)
        for cookie in cookies {
            cookieStorage.deleteCookie(cookie)
        }
    }

    /// Session request with one re-login retry on expiry. Never loops.
    func send(_ request: URLRequest, retryOnExpiry: Bool = true) async throws -> (Data, HTTPURLResponse) {
        var outgoing = request
        applyHeaders(to: &outgoing, attachCookie: true)
        let first = try await perform(outgoing)
        captureCookies(from: first.1, url: outgoing.url)
        if retryOnExpiry, SoulSyncRouteAuth.isSessionExpired(statusCode: first.1.statusCode, data: first.0) {
            try await relogin()
            var retry = request
            applyHeaders(to: &retry, attachCookie: true)
            let second = try await perform(retry)
            captureCookies(from: second.1, url: retry.url)
            return second
        }
        return first
    }

    private func performLogin(username: String, password: String) async throws {
        let body = try JSONEncoder().encode(SoulSyncLoginRequest(username: username, password: password))
        let (data, http) = try await sendRaw(path: "/api/auth/login", method: "POST", body: body, attachCookie: true)
        let decoded = try? JSONDecoder().decode(SoulSyncLoginResponse.self, from: data)
        if http.statusCode == 401 || decoded?.success == false {
            let message = decoded?.error ?? SoulSyncClient.serverErrorMessage(from: data) ?? "Invalid username or password"
            throw SoulSyncError.api(code: "HTTP_\(http.statusCode)", message: message)
        }
        guard (200...299).contains(http.statusCode), decoded?.success != false else {
            throw Self.error(from: data, statusCode: http.statusCode, fallback: "Couldn't sign in to SoulSync.")
        }
        if let profile = decoded?.profile {
            signedInProfile = SoulSyncSignedInProfile(id: profile.id, name: profile.name, isAdmin: profile.isAdmin)
        }
        Logger.integrations.debug("SoulSync session signed in")
    }

    private func verifyLaunchPIN(_ pin: String) async throws {
        let body = try JSONEncoder().encode(SoulSyncLaunchPINRequest(pin: pin))
        let (data, http) = try await sendRaw(path: "/api/profiles/verify-launch-pin", method: "POST", body: body, attachCookie: true)
        let decoded = try? JSONDecoder().decode(SoulSyncPINVerifyResponse.self, from: data)
        if http.statusCode == 401 || decoded?.success == false {
            let message = decoded?.error ?? "Invalid PIN"
            throw SoulSyncError.api(code: "HTTP_\(http.statusCode)", message: message)
        }
        guard (200...299).contains(http.statusCode) else {
            throw Self.error(from: data, statusCode: http.statusCode, fallback: "Invalid PIN")
        }
    }

    private func ensureProfileSelected(username: String, password: String, launchPIN: String) async throws {
        if let profile = try await refreshProfile() {
            signedInProfile = profile
            return
        }
        let (data, http) = try await sendRaw(path: "/api/profiles", method: "GET", body: nil, attachCookie: true)
        guard (200...299).contains(http.statusCode),
              let list = try? JSONDecoder().decode(SoulSyncProfileListResponse.self, from: data) else {
            return
        }
        let match = list.profiles.first { !$0.name.isEmpty && $0.name.caseInsensitiveCompare(username) == .orderedSame }
            ?? list.profiles.first { $0.isAdmin }
            ?? list.profiles.first
        guard let match else { return }
        let body = try JSONEncoder().encode(
            SoulSyncProfileSelectRequest(
                profileId: match.id,
                pin: launchPIN.isEmpty ? nil : launchPIN,
                password: password.isEmpty ? nil : password
            )
        )
        _ = try await sendRaw(path: "/api/profiles/select", method: "POST", body: body, attachCookie: true)
    }

    @discardableResult
    private func refreshProfile() async throws -> SoulSyncSignedInProfile? {
        let (data, http) = try await sendRaw(path: "/api/profiles/current", method: "GET", body: nil, attachCookie: true)
        guard (200...299).contains(http.statusCode),
              let current = try? JSONDecoder().decode(SoulSyncCurrentProfileResponse.self, from: data),
              current.success,
              let profile = current.profile,
              !current.loginRequired,
              !current.launchPINRequired else {
            return nil
        }
        let signed = SoulSyncSignedInProfile(id: profile.id, name: profile.name, isAdmin: profile.isAdmin)
        signedInProfile = signed
        return signed
    }

    private func sendRaw(path: String, method: String, body: Data?, attachCookie: Bool) async throws -> (Data, HTTPURLResponse) {
        let request = try makeRequest(path: path, method: method, body: body, attachCookie: attachCookie)
        let result = try await perform(request)
        captureCookies(from: result.1, url: request.url)
        return result
    }

    private func makeRequest(path: String, method: String, body: Data?, attachCookie: Bool) throws -> URLRequest {
        guard let baseURL else { throw SoulSyncError.badURL }
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { throw SoulSyncError.badURL }
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = basePath + path
        guard let url = components.url else { throw SoulSyncError.badURL }
        var request = URLRequest(url: url, timeoutInterval: SoulSyncClient.requestTimeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        applyHeaders(to: &request, attachCookie: attachCookie)
        return request
    }

    private func applyHeaders(to request: inout URLRequest, attachCookie: Bool) {
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (name, value) in extraHeaders {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if attachCookie, let header = cookieHeader() {
            request.setValue(header, forHTTPHeaderField: "Cookie")
        }
    }

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw SoulSyncError.cancelled
        } catch let error as URLError where error.code == .notConnectedToInternet || error.code == .networkConnectionLost {
            do {
                (data, response) = try await session.data(for: request)
            } catch {
                throw SoulSyncError.offline
            }
        } catch {
            throw SoulSyncError.transport(String(describing: error))
        }
        guard let http = response as? HTTPURLResponse else {
            throw SoulSyncError.transport("non-HTTP response")
        }
        return (data, http)
    }

    private func captureCookies(from response: HTTPURLResponse, url: URL?) {
        guard let url else { return }
        cookieStorage.cookieAcceptPolicy = .always
        var headerFields: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            guard let name = key as? String else { continue }
            if let text = value as? String {
                headerFields[name] = text
            } else if let list = value as? [String] {
                headerFields[name] = list.joined(separator: ", ")
            }
        }
        var parsed = HTTPCookie.cookies(withResponseHeaderFields: headerFields, for: url)
        if let setCookie = response.value(forHTTPHeaderField: "Set-Cookie") {
            parsed.append(contentsOf: HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": setCookie], for: url))
        }
        for cookie in parsed {
            cookieStorage.setCookie(cookie)
            if cookie.name == Self.cookieName, !cookie.value.isEmpty {
                capturedSessionValue = cookie.value
            }
        }
        if capturedSessionValue == nil, let stored = sessionCookie() {
            capturedSessionValue = stored.value
        }
    }

    private func sessionCookie() -> HTTPCookie? {
        let cookies: [HTTPCookie]
        if let baseURL {
            cookies = cookiesMatching(baseURL)
        } else {
            cookies = cookieStorage.cookies ?? []
        }
        return cookies.first { $0.name == Self.cookieName }
            ?? cookies.first { $0.name.lowercased().contains("session") }
    }

    /// `cookies(for:)` can miss cookies on `http://192.168.x.x:port` hosts.
    /// Fall back to every cookie whose domain matches the host.
    private func cookiesMatching(_ url: URL) -> [HTTPCookie] {
        if let matched = cookieStorage.cookies(for: url), !matched.isEmpty {
            return matched
        }
        guard let host = url.host?.lowercased(), !host.isEmpty else {
            return cookieStorage.cookies ?? []
        }
        return (cookieStorage.cookies ?? []).filter { cookie in
            let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return host == domain || host.hasSuffix("." + domain)
        }
    }

    private static func error(from data: Data, statusCode: Int, fallback: String) -> SoulSyncError {
        if let message = SoulSyncClient.serverErrorMessage(from: data), !message.isEmpty {
            return .api(code: "HTTP_\(statusCode)", message: message)
        }
        if let decoded = try? JSONDecoder().decode(SoulSyncLoginResponse.self, from: data),
           let message = decoded.error, !message.isEmpty {
            return .api(code: "HTTP_\(statusCode)", message: message)
        }
        return .api(code: "HTTP_\(statusCode)", message: fallback)
    }
}
