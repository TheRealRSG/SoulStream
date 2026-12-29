import Foundation
import Observation
import OSLog
import UIKit

nonisolated struct SoulSyncCredentials: Codable, Sendable {
    let apiKey: String
    var headers: [String: String] = [:]
    var apiKeyAutoCreated: Bool = false

    enum CodingKeys: String, CodingKey {
        case apiKey, headers, apiKeyAutoCreated
    }

    init(apiKey: String, headers: [String: String] = [:], apiKeyAutoCreated: Bool = false) {
        self.apiKey = apiKey
        self.headers = headers
        self.apiKeyAutoCreated = apiKeyAutoCreated
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        apiKey = try container.decodeIfPresent(String.self, forKey: .apiKey) ?? ""
        headers = try container.decodeIfPresent([String: String].self, forKey: .headers) ?? [:]
        apiKeyAutoCreated = try container.decodeIfPresent(Bool.self, forKey: .apiKeyAutoCreated) ?? false
    }
}

/// SoulSync connection: base URL in UserDefaults; API key, login secrets, and reverse-proxy headers in Keychain.
@Observable
@MainActor
final class SoulSyncSettings {
    @ObservationIgnored private let keychain: any KeychainServiceProtocol
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored let sessionManager: SoulSyncSessionManager
    @ObservationIgnored private let notifications: any SoulSyncNotificationScheduling
    @ObservationIgnored private var lastForegroundCheck: Date?
    @ObservationIgnored private var healthCheckInFlight = false

    @ObservationIgnored private var _baseURL: String
    private(set) var isConnected: Bool = false
    private(set) var isSignedIn: Bool = false
    private(set) var signedInName: String = ""
    private(set) var signedInIsAdmin: Bool = false
    private(set) var apiKeyAutoCreated: Bool = false
    private(set) var connectionRevision = 0
    private(set) var needsReauth: SoulSyncNeedsReauth?
    var presentSignInSheet = false

    var baseURL: String {
        access(keyPath: \.baseURL)
        return _baseURL
    }

    private static let baseURLKey = "app.soulstream.soulsync.baseURL"
    private static let credentialsKeychainKey = "app.soulstream.soulsync.credentials"
    private static let loginKeychainKey = "app.soulstream.soulsync.login"
    private static let sessionCookieKeychainKey = "app.soulstream.soulsync.session"
    private static let reauthNotifiedKey = "app.soulstream.soulsync.reauthNotified"
    private static let notificationPermissionAskedKey = "app.soulstream.soulsync.notificationPermissionAsked"
    static let foregroundThrottle: TimeInterval = 5 * 60

    init(
        keychain: any KeychainServiceProtocol,
        defaults: UserDefaults = .standard,
        sessionManager: SoulSyncSessionManager = SoulSyncSessionManager(),
        notifications: any SoulSyncNotificationScheduling = SoulSyncUserNotificationScheduler()
    ) {
        self.keychain = keychain
        self.defaults = defaults
        self.sessionManager = sessionManager
        self.notifications = notifications
        self._baseURL = defaults.string(forKey: Self.baseURLKey) ?? ""
    }

    func loadPersistedState() async {
        let creds = try? await keychain.retrieve(SoulSyncCredentials.self, forKey: Self.credentialsKeychainKey)
        let login = try? await keychain.retrieve(SoulSyncLoginCredentials.self, forKey: Self.loginKeychainKey)
        let storedCookie = try? await keychain.retrieve(String.self, forKey: Self.sessionCookieKeychainKey)
        let hasKey = !(creds?.apiKey.isEmpty ?? true)
        let hasLogin = login.map { !$0.password.isEmpty || !$0.launchPIN.isEmpty } ?? false
        withMutation(keyPath: \.isConnected) {
            isConnected = !_baseURL.isEmpty && (hasKey || hasLogin)
        }
        withMutation(keyPath: \.apiKeyAutoCreated) {
            apiKeyAutoCreated = creds?.apiKeyAutoCreated ?? false
        }
        await configureSession(login: login, headers: creds?.headers ?? [:])
        if let storedCookie, !storedCookie.isEmpty {
            await sessionManager.restoreSessionCookie(storedCookie)
        }
        if hasLogin || storedCookie?.isEmpty == false {
            do {
                try await sessionManager.ensureSignedIn()
                if let profile = await sessionManager.currentProfile() {
                    applySignedIn(profile)
                }
                await persistSessionCookie()
            } catch {
                Logger.integrations.debug("SoulSync saved session could not be restored")
            }
        }
        await evaluateSessionHealth(trigger: .launch)
        Logger.integrations.debug("SoulSync state loaded, connected=\(self.isConnected, privacy: .public)")
    }

    func currentCredentials() async -> SoulSyncCredentials? {
        try? await keychain.retrieve(SoulSyncCredentials.self, forKey: Self.credentialsKeychainKey)
    }

    func currentLogin() async -> SoulSyncLoginCredentials? {
        try? await keychain.retrieve(SoulSyncLoginCredentials.self, forKey: Self.loginKeychainKey)
    }

    func connect(baseURL: String, apiKey: String, headers: [String: String]) async throws {
        let trimmedURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        try await keychain.store(
            SoulSyncCredentials(apiKey: apiKey, headers: headers, apiKeyAutoCreated: false),
            forKey: Self.credentialsKeychainKey
        )
        defaults.set(trimmedURL, forKey: Self.baseURLKey)
        withMutation(keyPath: \.baseURL) { _baseURL = trimmedURL }
        withMutation(keyPath: \.apiKeyAutoCreated) { apiKeyAutoCreated = false }
        withMutation(keyPath: \.isConnected) { isConnected = true }
        connectionRevision += 1
        await configureSession(login: await currentLogin(), headers: headers)
    }

    func signIn(
        baseURL: String,
        username: String,
        password: String,
        launchPIN: String,
        headers: [String: String]
    ) async throws {
        let trimmedURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmedURL), url.scheme != nil, url.host != nil else {
            throw SoulSyncError.badURL
        }
        let login = SoulSyncLoginCredentials(
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            password: password,
            launchPIN: launchPIN
        )
        await sessionManager.configure(baseURL: url, headers: headers, credentials: login)
        let profile = try await sessionManager.signIn(
            username: login.username,
            password: login.password,
            launchPIN: login.launchPIN
        )
        try await keychain.store(login, forKey: Self.loginKeychainKey)
        defaults.set(trimmedURL, forKey: Self.baseURLKey)
        withMutation(keyPath: \.baseURL) { _baseURL = trimmedURL }
        applySignedIn(profile)
        await persistSessionCookie()
        guard await sessionManager.hasSessionCookie() else {
            throw SoulSyncError.api(
                code: "SESSION_COOKIE",
                message: "SoulSync signed in, but the session cookie was not stored. Try signing in again."
            )
        }

        let existing = await currentCredentials()
        var apiKey = existing?.apiKey ?? ""
        var autoCreated = existing?.apiKeyAutoCreated ?? false
        let existingWorks = await keyWorks(baseURL: trimmedURL, apiKey: apiKey, headers: headers)
        if !existingWorks {
            let created = try await sessionManager.createAdminAPIKey(label: Self.autoKeyLabel())
            apiKey = created.key
            autoCreated = true
        }
        try await keychain.store(
            SoulSyncCredentials(apiKey: apiKey, headers: headers, apiKeyAutoCreated: autoCreated),
            forKey: Self.credentialsKeychainKey
        )
        withMutation(keyPath: \.apiKeyAutoCreated) { apiKeyAutoCreated = autoCreated }
        withMutation(keyPath: \.isConnected) { isConnected = true }
        connectionRevision += 1
        await clearReauthState()
        await notifications.requestAuthorizationIfNeeded()
        defaults.set(true, forKey: Self.notificationPermissionAskedKey)
    }

    func signOut(removeAutoCreatedKey: Bool) async {
        await sessionManager.signOut()
        try? await keychain.delete(forKey: Self.loginKeychainKey)
        try? await keychain.delete(forKey: Self.sessionCookieKeychainKey)
        withMutation(keyPath: \.isSignedIn) { isSignedIn = false }
        withMutation(keyPath: \.signedInName) { signedInName = "" }
        withMutation(keyPath: \.signedInIsAdmin) { signedInIsAdmin = false }
        if removeAutoCreatedKey, apiKeyAutoCreated {
            if var creds = await currentCredentials() {
                creds = SoulSyncCredentials(apiKey: "", headers: creds.headers, apiKeyAutoCreated: false)
                try? await keychain.store(creds, forKey: Self.credentialsKeychainKey)
            }
            withMutation(keyPath: \.apiKeyAutoCreated) { apiKeyAutoCreated = false }
        }
        let creds = await currentCredentials()
        let hasKey = !(creds?.apiKey.isEmpty ?? true)
        withMutation(keyPath: \.isConnected) { isConnected = !_baseURL.isEmpty && hasKey }
        connectionRevision += 1
        await clearReauthState()
    }

    func disconnect() async {
        await sessionManager.signOut()
        try? await keychain.delete(forKey: Self.credentialsKeychainKey)
        try? await keychain.delete(forKey: Self.loginKeychainKey)
        try? await keychain.delete(forKey: Self.sessionCookieKeychainKey)
        defaults.removeObject(forKey: Self.baseURLKey)
        withMutation(keyPath: \.baseURL) { _baseURL = "" }
        withMutation(keyPath: \.isConnected) { isConnected = false }
        withMutation(keyPath: \.isSignedIn) { isSignedIn = false }
        withMutation(keyPath: \.signedInName) { signedInName = "" }
        withMutation(keyPath: \.signedInIsAdmin) { signedInIsAdmin = false }
        withMutation(keyPath: \.apiKeyAutoCreated) { apiKeyAutoCreated = false }
        connectionRevision += 1
        await clearReauthState()
    }

    func makeClient() async -> SoulSyncClient? {
        guard !_baseURL.isEmpty else { return nil }
        let creds = await currentCredentials()
        let login = await currentLogin()
        let apiKey = creds?.apiKey ?? ""
        let hasLogin = login.map { !$0.password.isEmpty || !$0.launchPIN.isEmpty } ?? false
        guard !apiKey.isEmpty || hasLogin || isSignedIn else { return nil }
        await configureSession(login: login, headers: creds?.headers ?? [:])
        if let storedCookie = try? await keychain.retrieve(String.self, forKey: Self.sessionCookieKeychainKey),
           !storedCookie.isEmpty,
           await sessionManager.hasSessionCookie() == false {
            await sessionManager.restoreSessionCookie(storedCookie)
        }
        return SoulSyncClient(
            urlString: _baseURL,
            apiKey: apiKey,
            headers: creds?.headers ?? [:],
            sessionManager: sessionManager,
            beforeAdminAction: { [weak self] in
                await self?.evaluateSessionHealth(trigger: .adminAction)
            }
        )
    }

    func evaluateSessionHealth(trigger: SoulSyncSessionCheckTrigger) async {
        if trigger == .foreground {
            if let lastForegroundCheck, Date().timeIntervalSince(lastForegroundCheck) < Self.foregroundThrottle {
                return
            }
            lastForegroundCheck = Date()
        }
        guard !_baseURL.isEmpty else { return }
        let login = await currentLogin()
        let hasLogin = login.map { !$0.password.isEmpty || !$0.launchPIN.isEmpty || !$0.username.isEmpty } ?? false
        let hasCookie = await sessionManager.hasSessionCookie()
        guard hasLogin || hasCookie || isSignedIn else { return }
        if healthCheckInFlight { return }
        healthCheckInFlight = true
        defer { healthCheckInFlight = false }

        await configureSession(login: login, headers: (await currentCredentials())?.headers ?? [:])
        if let storedCookie = try? await keychain.retrieve(String.self, forKey: Self.sessionCookieKeychainKey),
           !storedCookie.isEmpty,
           await sessionManager.hasSessionCookie() == false {
            await sessionManager.restoreSessionCookie(storedCookie)
        }

        let health = await sessionManager.checkHealth()
        switch health {
        case .unreachable, .notRequired:
            return
        case .valid:
            if trigger == .adminAction, await sessionManager.stepUpNeeded() {
                do {
                    try await sessionManager.confirmStepUp()
                } catch {
                    await markNeedsReauth(reason: .stepUpRequired, username: login?.username ?? signedInName)
                }
            } else if needsReauth != nil {
                await clearReauthState()
            }
            if let profile = await sessionManager.currentProfile() {
                applySignedIn(profile)
            }
            await persistSessionCookie()
        case .expired(let reason):
            if await sessionManager.hasStoredLoginSecret() {
                do {
                    try await sessionManager.relogin()
                    if let profile = await sessionManager.currentProfile() {
                        applySignedIn(profile)
                    }
                    await persistSessionCookie()
                    await clearReauthState()
                    return
                } catch {
                    let rejected: SoulSyncReauthReason = {
                        if case .api = error as? SoulSyncError { return .credentialsRejected }
                        return reason
                    }()
                    await markNeedsReauth(reason: rejected, username: login?.username ?? "")
                    return
                }
            }
            await markNeedsReauth(
                reason: await sessionManager.hasStoredLoginSecret() ? reason : .noStoredCredentials,
                username: login?.username ?? ""
            )
        }
    }

    func openSignInFromDeepLink() {
        presentSignInSheet = true
        if usernameForSignIn.isEmpty {
            Task { await refreshPrefillUsername() }
        }
    }

    func handleOpenURL(_ url: URL) -> Bool {
        guard SoulSyncSignInLink.matches(url) else { return false }
        openSignInFromDeepLink()
        return true
    }

    var usernameForSignIn: String {
        needsReauth?.username ?? signedInName
    }

    private func refreshPrefillUsername() async {
        if let login = await currentLogin(), !login.username.isEmpty {
            if var current = needsReauth {
                current.username = login.username
                withMutation(keyPath: \.needsReauth) { needsReauth = current }
            }
        }
    }

    private func markNeedsReauth(reason: SoulSyncReauthReason, username: String) async {
        withMutation(keyPath: \.needsReauth) {
            needsReauth = SoulSyncNeedsReauth(reason: reason, username: username)
        }
        withMutation(keyPath: \.isSignedIn) { isSignedIn = false }
        let alreadyNotified = defaults.bool(forKey: Self.reauthNotifiedKey)
        guard !alreadyNotified else { return }
        defaults.set(true, forKey: Self.reauthNotifiedKey)
        await notifications.postReauthNotification(reason: reason.shortMessage)
    }

    private func clearReauthState() async {
        withMutation(keyPath: \.needsReauth) { needsReauth = nil }
        presentSignInSheet = false
        defaults.set(false, forKey: Self.reauthNotifiedKey)
        await notifications.clearReauthNotifications()
    }

    private func configureSession(login: SoulSyncLoginCredentials?, headers: [String: String]) async {
        guard let url = URL(string: _baseURL), url.scheme != nil, url.host != nil else { return }
        await sessionManager.configure(baseURL: url, headers: headers, credentials: login)
    }

    private func persistSessionCookie() async {
        guard let value = await sessionManager.sessionCookieValue(), !value.isEmpty else { return }
        try? await keychain.store(value, forKey: Self.sessionCookieKeychainKey)
    }

    private func applySignedIn(_ profile: SoulSyncSignedInProfile) {
        withMutation(keyPath: \.isSignedIn) { isSignedIn = true }
        withMutation(keyPath: \.signedInName) { signedInName = profile.name }
        withMutation(keyPath: \.signedInIsAdmin) { signedInIsAdmin = profile.isAdmin }
    }

    private func keyWorks(baseURL: String, apiKey: String, headers: [String: String]) async -> Bool {
        guard !apiKey.isEmpty, let client = SoulSyncClient(urlString: baseURL, apiKey: apiKey, headers: headers) else {
            return false
        }
        do {
            _ = try await client.systemStatus()
            return true
        } catch {
            return false
        }
    }

    static func autoKeyLabel(deviceName: String = UIDevice.current.name) -> String {
        let trimmed = deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? "iPhone" : trimmed
        return "SoulStream on \(name)"
    }
}
