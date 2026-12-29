import Foundation
import Testing
@testable import SoulStream

private final class MockSoulSyncNotifications: SoulSyncNotificationScheduling, @unchecked Sendable {
    private let lock = NSLock()
    private var _permissionRequests = 0
    private var _posts: [String] = []
    private var _clears = 0

    var permissionRequests: Int { lock.withLock { _permissionRequests } }
    var posts: [String] { lock.withLock { _posts } }
    var clears: Int { lock.withLock { _clears } }

    func requestAuthorizationIfNeeded() async {
        lock.withLock { _permissionRequests += 1 }
    }

    func postReauthNotification(reason: String) async {
        lock.withLock { _posts.append(reason) }
    }

    func clearReauthNotifications() async {
        lock.withLock { _clears += 1 }
    }
}

@Suite("SoulSync session health and reauth", .serialized)
@MainActor
struct SoulSyncSessionHealthTests {
    private func makeSession() -> (URLSession, HTTPCookieStorage) {
        let storage = URLSessionConfiguration.ephemeral.httpCookieStorage ?? HTTPCookieStorage.shared
        storage.cookies?.forEach { storage.deleteCookie($0) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SoulSyncAuthStubProtocol.self]
        config.httpCookieStorage = storage
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        return (URLSession(configuration: config), storage)
    }

    private func makeManager() async -> SoulSyncSessionManager {
        let (session, storage) = makeSession()
        let manager = SoulSyncSessionManager(session: session, cookieStorage: storage)
        await manager.configure(
            baseURL: URL(string: "http://soulsync.invalid:8008")!,
            headers: [:],
            credentials: SoulSyncLoginCredentials(username: "josh", password: "fixture-password", launchPIN: "")
        )
        await manager.restoreSessionCookie("fixture-session")
        return manager
    }

    @Test func classifiesValidExpiredAndUnreachableHealth() async throws {
        SoulSyncAuthStubProtocol.reset()
        let manager = await makeManager()

        SoulSyncAuthStubProtocol.enqueue(
            "/api/profiles/current",
            body: #"{"success":true,"profile":{"id":1,"name":"josh","is_admin":true},"launch_pin_required":false,"login_mode":true}"#
        )
        #expect(await manager.checkHealth() == .valid)

        SoulSyncAuthStubProtocol.enqueue(
            "/api/profiles/current",
            body: #"{"success":false,"login_required":true,"login_mode":true}"#
        )
        #expect(await manager.checkHealth() == .expired(.loginRequired))

        SoulSyncAuthStubProtocol.enqueue(
            "/api/profiles/current",
            status: 401,
            body: #"{"error":"locked","launch_pin_required":true}"#
        )
        #expect(await manager.checkHealth() == .expired(.locked))

        SoulSyncAuthStubProtocol.enqueue(
            "/api/profiles/current",
            status: 403,
            body: #"{"error":"signed_out","signed_out":true}"#
        )
        #expect(await manager.checkHealth() == .expired(.signedOut))

        let classified = await manager.classifyHealth(
            data: Data(#"{"success":false,"login_required":true}"#.utf8),
            statusCode: 401
        )
        #expect(classified == .expired(.loginRequired))
    }

    @Test func unreachableTransportIsNotTreatedAsExpired() async {
        let manager = SoulSyncSessionManager()
        await manager.configure(
            baseURL: URL(string: "http://127.0.0.1:1")!,
            headers: [:],
            credentials: SoulSyncLoginCredentials(username: "josh", password: "fixture-password", launchPIN: "")
        )
        let health = await manager.checkHealth()
        #expect(health == .unreachable)
    }

    @Test func silentReloginSuccessLeavesNoReauthState() async throws {
        SoulSyncAuthStubProtocol.reset()
        let notifications = MockSoulSyncNotifications()
        let settings = try await makeSettings(notifications: notifications, password: "fixture-password")

        SoulSyncAuthStubProtocol.enqueue(
            "/api/profiles/current",
            body: #"{"success":false,"login_required":true,"login_mode":true}"#
        )
        enqueueSuccessfulLogin()
        await settings.evaluateSessionHealth(trigger: .launch)

        #expect(settings.needsReauth == nil)
        #expect(settings.isSignedIn)
        #expect(notifications.posts.isEmpty)
        #expect(await settings.sessionManager.hasSessionCookie())
    }

    @Test func failedSilentReloginSetsNeedsReauthAndNotifiesOnce() async throws {
        SoulSyncAuthStubProtocol.reset()
        let notifications = MockSoulSyncNotifications()
        let settings = try await makeSettings(notifications: notifications, password: "wrong-password")

        enqueueExpiredThenRejectedLogin()
        await settings.evaluateSessionHealth(trigger: .requestsTab)
        #expect(settings.needsReauth?.reason == .credentialsRejected)
        #expect(settings.needsReauth?.username == "josh")
        #expect(notifications.posts.count == 1)
        #expect(notifications.posts.first == SoulSyncReauthReason.credentialsRejected.shortMessage)

        enqueueExpiredThenRejectedLogin()
        await settings.evaluateSessionHealth(trigger: .adminAction)
        #expect(notifications.posts.count == 1)
        #expect(settings.needsReauth != nil)
    }

    @Test func missingStoredPasswordSetsNeedsReauthWithoutSilentLogin() async throws {
        SoulSyncAuthStubProtocol.reset()
        let notifications = MockSoulSyncNotifications()
        let settings = try await makeSettings(notifications: notifications, password: "")

        SoulSyncAuthStubProtocol.enqueue(
            "/api/profiles/current",
            body: #"{"success":false,"login_required":true}"#
        )
        await settings.evaluateSessionHealth(trigger: .launch)
        #expect(settings.needsReauth?.reason == .noStoredCredentials)
        #expect(notifications.posts.count == 1)
        #expect(SoulSyncAuthStubProtocol.recordedRequests().contains { $0.url?.path == "/api/auth/login" } == false)
    }

    @Test func unreachableHealthDoesNotNotifyOrRequireReauth() async throws {
        let notifications = MockSoulSyncNotifications()
        let defaults = UserDefaults(suiteName: "soulsync-health-\(UUID())")!
        let keychain = MockKeychain()
        try await keychain.store(
            SoulSyncLoginCredentials(username: "josh", password: "fixture-password", launchPIN: ""),
            forKey: "app.soulstream.soulsync.login"
        )
        defaults.set("http://127.0.0.1:1", forKey: "app.soulstream.soulsync.baseURL")
        let settings = SoulSyncSettings(
            keychain: keychain,
            defaults: defaults,
            sessionManager: SoulSyncSessionManager(),
            notifications: notifications
        )
        await settings.evaluateSessionHealth(trigger: .foreground)
        #expect(settings.needsReauth == nil)
        #expect(notifications.posts.isEmpty)
    }

    @Test func successfulSignInClearsReauthAndNotifications() async throws {
        SoulSyncAuthStubProtocol.reset()
        let notifications = MockSoulSyncNotifications()
        let settings = try await makeSettings(notifications: notifications, password: "wrong-password")
        enqueueExpiredThenRejectedLogin()
        await settings.evaluateSessionHealth(trigger: .launch)
        #expect(settings.needsReauth != nil)
        #expect(notifications.posts.count == 1)

        enqueueSuccessfulLogin()
        SoulSyncAuthStubProtocol.enqueue(
            "/api/profiles/current",
            body: #"{"success":true,"profile":{"id":1,"name":"josh","is_admin":true},"launch_pin_required":false,"login_mode":true}"#
        )
        SoulSyncAuthStubProtocol.enqueue(
            "/api/auth/reauth",
            body: #"{"success":true,"needed":false,"fresh":true,"methods":[]}"#
        )
        SoulSyncAuthStubProtocol.enqueue(
            "/api/v1/api-keys-internal/generate",
            body: #"{"success":true,"data":{"key":"sk_fixture_created_once","id":"key-1","label":"SoulStream on Test Phone","scope":"admin"}}"#
        )
        try await settings.signIn(
            baseURL: "http://soulsync.invalid:8008",
            username: "josh",
            password: "fixture-password",
            launchPIN: "",
            headers: [:]
        )
        #expect(settings.needsReauth == nil)
        #expect(notifications.clears >= 1)
        #expect(notifications.permissionRequests == 1)
        #expect(settings.presentSignInSheet == false)
    }

    @Test func deepLinkRoutesToSignInSheet() async throws {
        let notifications = MockSoulSyncNotifications()
        let settings = try await makeSettings(notifications: notifications, password: "fixture-password")
        #expect(SoulSyncSignInLink.matches(URL(string: "soulstream://soulsync/signin")!))
        #expect(SoulSyncSignInLink.matches(URL(string: "soulstream://join?session=s&token=t")!) == false)
        #expect(settings.handleOpenURL(URL(string: "soulstream://soulsync/signin")!))
        #expect(settings.presentSignInSheet)
        #expect(settings.handleOpenURL(URL(string: "soulstream://other")!) == false)
    }

    private func makeSettings(
        notifications: MockSoulSyncNotifications,
        password: String
    ) async throws -> SoulSyncSettings {
        let defaults = UserDefaults(suiteName: "soulsync-health-\(UUID())")!
        defaults.set("http://soulsync.invalid:8008", forKey: "app.soulstream.soulsync.baseURL")
        let keychain = MockKeychain()
        try await keychain.store(
            SoulSyncLoginCredentials(username: "josh", password: password, launchPIN: ""),
            forKey: "app.soulstream.soulsync.login"
        )
        try await keychain.store("fixture-session", forKey: "app.soulstream.soulsync.session")
        let (session, storage) = makeSession()
        let manager = SoulSyncSessionManager(session: session, cookieStorage: storage)
        let settings = SoulSyncSettings(
            keychain: keychain,
            defaults: defaults,
            sessionManager: manager,
            notifications: notifications
        )
        await manager.configure(
            baseURL: URL(string: "http://soulsync.invalid:8008")!,
            headers: [:],
            credentials: SoulSyncLoginCredentials(username: "josh", password: password, launchPIN: "")
        )
        await manager.restoreSessionCookie("fixture-session")
        return settings
    }

    private func enqueueSuccessfulLogin() {
        SoulSyncAuthStubProtocol.enqueue(
            "/api/profiles/current",
            body: #"{"success":false,"login_required":true}"#
        )
        SoulSyncAuthStubProtocol.enqueue(
            "/api/auth/login",
            body: #"{"success":true,"profile":{"id":1,"name":"josh","is_admin":true}}"#,
            headers: ["Set-Cookie": "soulsync_session=fixture-session-2; Path=/; HttpOnly"]
        )
        SoulSyncAuthStubProtocol.enqueue(
            "/api/profiles/current",
            body: #"{"success":true,"profile":{"id":1,"name":"josh","is_admin":true},"launch_pin_required":false,"login_mode":true}"#
        )
        SoulSyncAuthStubProtocol.enqueue(
            "/api/profiles/current",
            body: #"{"success":true,"profile":{"id":1,"name":"josh","is_admin":true},"launch_pin_required":false,"login_mode":true}"#
        )
    }

    private func enqueueExpiredThenRejectedLogin() {
        SoulSyncAuthStubProtocol.enqueue(
            "/api/profiles/current",
            body: #"{"success":false,"login_required":true,"login_mode":true}"#
        )
        SoulSyncAuthStubProtocol.enqueue(
            "/api/profiles/current",
            body: #"{"success":false,"login_required":true}"#
        )
        SoulSyncAuthStubProtocol.enqueue(
            "/api/auth/login",
            status: 401,
            body: #"{"success":false,"error":"Invalid username or password"}"#
        )
    }
}
