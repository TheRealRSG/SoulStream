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
            let config = URLSessionConfiguration.ephemeral
            config.httpCookieStorage = storage
            config.httpCookieAcceptPolicy = .always
            config.httpShouldSetCookies = true
            config.timeoutIntervalForRequest = SoulSyncClient.requestTimeout
            self.cookieStorage = storage
            self.session = URLSession(configuration: config)
        }
    }

    var urlSession: URLSession { session }

    func configure(baseURL: URL, headers: [String: String], credentials: SoulSyncLoginCredentials?) {
        if self.baseURL != baseURL {
            clearCookies()
            signedInProfile = nil
        }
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
        sessionCookie() != nil
    }

    func hasLoginMaterial() -> Bool {
        if hasSessionCookie() { return true }
        guard let credentials else { return false }
        return !credentials.password.isEmpty || !credentials.launchPIN.isEmpty
    }

    func cookieHeader() -> String? {
        guard let cookie = sessionCookie() else { return nil }
        return "\(cookie.name)=\(cookie.value)"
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
        if http.statusCode == 401 {
            if SoulSyncRouteAuth.isSessionExpired(statusCode: http.statusCode, data: data) {
                if credentials?.launchPIN.isEmpty == false, credentials?.username.isEmpty != false {
                    return .launchPINRequired
                }
                return .loginRequired
            }
        }
        return .open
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
        return try await refreshProfile() ?? SoulSyncSignedInProfile(id: 1, name: trimmedUser.isEmpty ? "Admin" : trimmedUser, isAdmin: true)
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
        if var credentials {
            credentials.password = ""
            credentials.launchPIN = ""
            self.credentials = credentials
        }
    }

    func clearCookies() {
        guard let baseURL else {
            cookieStorage.cookies?.forEach { cookieStorage.deleteCookie($0) }
            return
        }
        let cookies = cookieStorage.cookies(for: baseURL) ?? cookieStorage.cookies ?? []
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
        let headerFields = response.allHeaderFields.reduce(into: [String: String]()) { result, pair in
            if let key = pair.key as? String, let value = pair.value as? String {
                result[key] = value
            }
        }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: headerFields, for: url)
        for cookie in cookies {
            cookieStorage.setCookie(cookie)
        }
        if let setCookie = response.value(forHTTPHeaderField: "Set-Cookie") {
            let parsed = HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": setCookie], for: url)
            for cookie in parsed {
                cookieStorage.setCookie(cookie)
            }
        }
    }

    private func sessionCookie() -> HTTPCookie? {
        let cookies: [HTTPCookie]
        if let baseURL {
            cookies = cookieStorage.cookies(for: baseURL) ?? []
        } else {
            cookies = cookieStorage.cookies ?? []
        }
        return cookies.first { $0.name == Self.cookieName }
            ?? cookies.first { $0.name.lowercased().contains("session") }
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
