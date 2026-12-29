import Foundation
import Testing
import Synchronization
@testable import Minidisc

private nonisolated final class SoulSyncAuthStubProtocol: URLProtocol, @unchecked Sendable {
    struct Stub: Sendable {
        var status: Int
        var body: String
        var headers: [String: String]
    }

    private struct State: Sendable {
        var queues: [String: [Stub]] = [:]
        var requests: [URLRequest] = []
    }

    private static let state = Mutex(State())

    static func reset() {
        state.withLock { $0 = State() }
    }

    static func enqueue(_ path: String, status: Int = 200, body: String, headers: [String: String] = [:]) {
        state.withLock { $0.queues[path, default: []].append(Stub(status: status, body: body, headers: headers)) }
    }

    static func recordedRequests() -> [URLRequest] {
        state.withLock { $0.requests }
    }

    static func recordedBodies(for path: String) -> [Data] {
        state.withLock { snapshot in
            snapshot.requests.compactMap { request in
                guard request.url?.path == path else { return nil }
                return request.httpBody ?? body(from: request.httpBodyStream)
            }
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var captured = request
        if captured.httpBody == nil, let stream = request.httpBodyStream {
            captured.httpBody = Self.body(from: stream)
        }
        Self.state.withLock { $0.requests.append(captured) }
        let path = request.url?.path ?? ""
        let stub = Self.state.withLock { state -> Stub in
            if var queue = state.queues[path], !queue.isEmpty {
                let next = queue.removeFirst()
                state.queues[path] = queue
                return next
            }
            return Stub(status: 404, body: "{}", headers: [:])
        }
        var headers = stub.headers
        if headers["Content-Type"] == nil {
            headers["Content-Type"] = "application/json"
        }
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: stub.status,
            httpVersion: nil,
            headerFields: headers
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(stub.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func body(from stream: InputStream?) -> Data? {
        guard let stream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}

@Suite("SoulSync login and session auth", .serialized)
struct SoulSyncAuthTests {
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

    @Test func encodesLoginPayloadWithUsernameAndPassword() throws {
        let data = try JSONEncoder().encode(SoulSyncLoginRequest(username: "josh", password: "fixture-password"))
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["username"] as? String == "josh")
        #expect(object["password"] as? String == "fixture-password")
        #expect(object["pin"] == nil)
    }

    @Test func decodesSuccessfulLoginResponse() throws {
        let json = """
        {"success":true,"profile":{"id":1,"name":"josh","is_admin":true}}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(SoulSyncLoginResponse.self, from: json)
        #expect(decoded.success)
        #expect(decoded.profile?.id == 1)
        #expect(decoded.profile?.name == "josh")
        #expect(decoded.profile?.isAdmin == true)
    }

    @Test func decodesWrongPasswordLoginResponse() throws {
        let json = """
        {"success":false,"error":"Invalid username or password"}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(SoulSyncLoginResponse.self, from: json)
        #expect(decoded.success == false)
        #expect(decoded.error == "Invalid username or password")
    }

    @Test func decodesCurrentProfileLoginAndPINFlags() throws {
        let login = try JSONDecoder().decode(
            SoulSyncCurrentProfileResponse.self,
            from: Data(#"{"success":false,"login_required":true}"#.utf8)
        )
        #expect(login.loginRequired)

        let pin = try JSONDecoder().decode(
            SoulSyncCurrentProfileResponse.self,
            from: Data(#"{"success":true,"profile":{"id":1,"name":"Admin","is_admin":true},"launch_pin_required":true,"login_mode":false}"#.utf8)
        )
        #expect(pin.launchPINRequired)
        #expect(pin.profile?.name == "Admin")
    }

    @Test func decodesCreatedAPIKeyFromEnvelopeAndDirectBody() throws {
        let envelope = """
        {"success":true,"data":{"key":"sk_fixture_created_once","id":"key-1","label":"SoulStream on Test Phone","key_prefix":"sk_fixtur","scope":"admin","created_at":"2026-01-01T00:00:00Z"},"error":null,"pagination":null}
        """.data(using: .utf8)!
        let created = try SoulSyncCreatedAPIKey.decode(from: envelope)
        #expect(created.key == "sk_fixture_created_once")
        #expect(created.label == "SoulStream on Test Phone")
        #expect(created.scope == "admin")

        let direct = """
        {"success":true,"key":"spk_fixture_profile","id":9,"label":"phone","key_prefix":"spk_fixt","scope":"admin"}
        """.data(using: .utf8)!
        let profileKey = try SoulSyncCreatedAPIKey.decode(from: direct)
        #expect(profileKey.key == "spk_fixture_profile")
        #expect(profileKey.id == "9")
    }

    @Test func routeAuthPrefersSessionForAdminOnlyAndKeyForV1() {
        #expect(SoulSyncRouteAuth.preferred(path: "/api/v1/wishlist", method: "GET") == .apiKey)
        #expect(SoulSyncRouteAuth.preferred(path: "/api/v1/system/status", method: "GET") == .apiKey)
        #expect(SoulSyncRouteAuth.preferred(path: "/api/quarantine/list", method: "GET") == .apiKey)
        #expect(SoulSyncRouteAuth.preferred(path: "/api/quarantine/q1/approve", method: "POST") == .sessionPreferred)
        #expect(SoulSyncRouteAuth.preferred(path: "/api/quarantine/q1", method: "DELETE") == .sessionPreferred)
        #expect(SoulSyncRouteAuth.preferred(path: "/api/verification/5/approve", method: "POST") == .sessionPreferred)
        #expect(SoulSyncRouteAuth.preferred(path: "/api/verification/5/delete", method: "POST") == .sessionPreferred)
        #expect(SoulSyncRouteAuth.preferred(path: "/api/v1/api-keys-internal/generate", method: "POST") == .sessionPreferred)
        #expect(SoulSyncRouteAuth.isAdminOnly(path: "/api/requests/music/approve", method: "POST") == false)
    }

    @Test func detectsSessionExpiryAndAdminRefusal() {
        let expired = Data(#"{"error":"login_required","login_required":true}"#.utf8)
        #expect(SoulSyncRouteAuth.isSessionExpired(statusCode: 401, data: expired))

        let locked = Data(#"{"error":"locked","launch_pin_required":true}"#.utf8)
        #expect(SoulSyncRouteAuth.isSessionExpired(statusCode: 401, data: locked))

        let admin = Data(#"{"success":false,"error":"Admin access required"}"#.utf8)
        #expect(SoulSyncRouteAuth.isAdminRefusal(statusCode: 403, data: admin, error: nil))
        #expect(SoulSyncRouteAuth.isSessionExpired(statusCode: 403, data: admin) == false)

        let reauth = Data(#"{"success":false,"error":"reauth_required","message":"Confirm it's you to do this."}"#.utf8)
        #expect(SoulSyncRouteAuth.isReauthRequired(statusCode: 403, data: reauth))
    }

    @Test func loginStoresSessionCookieAndSendsItOnTheNextRequest() async throws {
        SoulSyncAuthStubProtocol.reset()
        SoulSyncAuthStubProtocol.enqueue(
            "/api/profiles/current",
            body: #"{"success":false,"login_required":true}"#
        )
        SoulSyncAuthStubProtocol.enqueue(
            "/api/auth/login",
            body: #"{"success":true,"profile":{"id":1,"name":"josh","is_admin":true}}"#,
            headers: ["Set-Cookie": "soulsync_session=fixture-session; Path=/; HttpOnly"]
        )
        SoulSyncAuthStubProtocol.enqueue(
            "/api/profiles/current",
            body: #"{"success":true,"profile":{"id":1,"name":"josh","is_admin":true},"launch_pin_required":false,"login_mode":true}"#
        )
        SoulSyncAuthStubProtocol.enqueue(
            "/api/profiles/current",
            body: #"{"success":true,"profile":{"id":1,"name":"josh","is_admin":true},"launch_pin_required":false,"login_mode":true}"#
        )

        let (session, storage) = makeSession()
        let manager = SoulSyncSessionManager(session: session, cookieStorage: storage)
        await manager.configure(
            baseURL: URL(string: "http://soulsync.invalid:8008")!,
            headers: [:],
            credentials: SoulSyncLoginCredentials(username: "josh", password: "fixture-password", launchPIN: "")
        )
        let profile = try await manager.signIn(username: "josh", password: "fixture-password", launchPIN: "")
        #expect(profile.name == "josh")
        #expect(await manager.hasSessionCookie())
        #expect(await manager.cookieHeader()?.contains("soulsync_session=fixture-session") == true)

        let loginBodies = SoulSyncAuthStubProtocol.recordedBodies(for: "/api/auth/login")
        let loginBody = try #require(loginBodies.first)
        let object = try #require(JSONSerialization.jsonObject(with: loginBody) as? [String: Any])
        #expect(object["username"] as? String == "josh")
        #expect(object["password"] as? String == "fixture-password")

        let later = SoulSyncAuthStubProtocol.recordedRequests().last
        #expect(later?.value(forHTTPHeaderField: "Cookie")?.contains("soulsync_session=fixture-session") == true)
    }

    @Test func sessionRequestRelogsInOnceAfterExpiry() async throws {
        SoulSyncAuthStubProtocol.reset()
        SoulSyncAuthStubProtocol.enqueue(
            "/api/quarantine/q1/approve",
            status: 401,
            body: #"{"error":"login_required","login_required":true}"#
        )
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
        SoulSyncAuthStubProtocol.enqueue(
            "/api/quarantine/q1/approve",
            body: #"{"success":true}"#
        )

        let (session, storage) = makeSession()
        let manager = SoulSyncSessionManager(session: session, cookieStorage: storage)
        await manager.configure(
            baseURL: URL(string: "http://soulsync.invalid:8008")!,
            headers: [:],
            credentials: SoulSyncLoginCredentials(username: "josh", password: "fixture-password", launchPIN: "")
        )

        var request = URLRequest(url: URL(string: "http://soulsync.invalid:8008/api/quarantine/q1/approve")!)
        request.httpMethod = "POST"
        request.httpBody = Data(#"{"remove_siblings":true}"#.utf8)
        let (data, http) = try await manager.send(request, retryOnExpiry: true)
        #expect(http.statusCode == 200)
        #expect(String(data: data, encoding: .utf8)?.contains("success") == true)

        let approveCalls = SoulSyncAuthStubProtocol.recordedRequests().filter { $0.url?.path == "/api/quarantine/q1/approve" }
        #expect(approveCalls.count == 2)
        let loginCalls = SoulSyncAuthStubProtocol.recordedRequests().filter { $0.url?.path == "/api/auth/login" }
        #expect(loginCalls.count == 1)
    }

    @Test func signedInClientUsesSessionForAdminOnlyApprove() async throws {
        SoulSyncAuthStubProtocol.reset()
        SoulSyncAuthStubProtocol.enqueue(
            "/api/profiles/current",
            body: #"{"success":true,"profile":{"id":1,"name":"josh","is_admin":true},"launch_pin_required":false,"login_mode":true}"#
        )
        SoulSyncAuthStubProtocol.enqueue(
            "/api/quarantine/q1/approve",
            body: #"{"success":true}"#
        )

        let (session, storage) = makeSession()
        let manager = SoulSyncSessionManager(session: session, cookieStorage: storage)
        await manager.configure(
            baseURL: URL(string: "http://soulsync.invalid:8008")!,
            headers: [:],
            credentials: SoulSyncLoginCredentials(username: "josh", password: "fixture-password", launchPIN: "")
        )
        let client = SoulSyncClient(
            urlString: "http://soulsync.invalid:8008",
            apiKey: "fixture-key",
            session: session,
            sessionManager: manager
        )!
        try await client.approveQuarantine(id: "q1")

        let approve = try #require(SoulSyncAuthStubProtocol.recordedRequests().first { $0.url?.path == "/api/quarantine/q1/approve" })
        #expect(approve.value(forHTTPHeaderField: "X-API-Key") == nil)
        #expect(approve.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func apiKeyClientFallsBackToSessionAfterAdminRefusal() async throws {
        SoulSyncAuthStubProtocol.reset()
        SoulSyncAuthStubProtocol.enqueue(
            "/api/downloads/all",
            status: 403,
            body: #"{"success":false,"error":"Admin access required"}"#
        )
        SoulSyncAuthStubProtocol.enqueue(
            "/api/profiles/current",
            body: #"{"success":true,"profile":{"id":1,"name":"josh","is_admin":true},"launch_pin_required":false,"login_mode":true}"#
        )
        SoulSyncAuthStubProtocol.enqueue(
            "/api/downloads/all",
            body: #"{"downloads":[]}"#
        )

        let (session, storage) = makeSession()
        let manager = SoulSyncSessionManager(session: session, cookieStorage: storage)
        await manager.configure(
            baseURL: URL(string: "http://soulsync.invalid:8008")!,
            headers: [:],
            credentials: SoulSyncLoginCredentials(username: "josh", password: "fixture-password", launchPIN: "")
        )
        let client = SoulSyncClient(
            urlString: "http://soulsync.invalid:8008",
            apiKey: "fixture-key",
            session: session,
            sessionManager: manager
        )!
        // `/api/downloads/all` is a key route. An admin refusal retries once with the session.
        let downloads: SoulSyncUnifiedDownloads = try await client.getWeb(
            path: "/api/downloads/all",
            query: [URLQueryItem(name: "limit", value: "300")],
            auth: .apiKey
        )
        #expect(downloads.downloads.isEmpty)

        let calls = SoulSyncAuthStubProtocol.recordedRequests().filter { $0.url?.path == "/api/downloads/all" }
        #expect(calls.count == 2)
        #expect(calls.first?.value(forHTTPHeaderField: "X-API-Key") == "fixture-key")
        #expect(calls.last?.value(forHTTPHeaderField: "X-API-Key") == nil)
    }
}

@Suite("Toast error duration")
struct ToastErrorDurationTests {
    @Test func errorDurationIsAtLeastTenSecondsPlusSixtyMillisecondsPerCharacter() {
        #expect(ToastService.errorDuration(for: "") == 10)
        #expect(ToastService.errorDuration(for: "Admin access required") == 10 + (21 * 0.06))
        let long = String(repeating: "a", count: 128)
        #expect(ToastService.errorDuration(for: long) == 10 + (128 * 0.06))
    }

    @Test @MainActor func errorToastsStayUntilDismissed() {
        let service = ToastService()
        service.showError("Admin access required")
        #expect(service.current?.staysUntilDismissed == true)
        #expect(service.current?.duration == 0)
        service.dismiss()
        #expect(service.current == nil)
    }
}
