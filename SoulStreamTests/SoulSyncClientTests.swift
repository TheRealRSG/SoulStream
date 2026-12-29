import Foundation
import Testing
import Synchronization
@testable import SoulStream

private nonisolated final class SoulSyncStubProtocol: URLProtocol, @unchecked Sendable {
    private struct StubbedResponse: Sendable {
        let status: Int
        let body: String
    }

    private struct State: Sendable {
        var responses: [String: StubbedResponse] = [:]
        var bodies: [String: Data] = [:]
        var methods: [String: String] = [:]
    }

    private static let state = Mutex(State())

    static func reset() {
        state.withLock { $0 = State() }
    }

    static func stub(_ path: String, status: Int = 200, body: String) {
        state.withLock { $0.responses[path] = StubbedResponse(status: status, body: body) }
    }

    static func requestBody(for path: String) -> Data? {
        state.withLock { $0.bodies[path] }
    }

    static func method(for path: String) -> String? {
        state.withLock { $0.methods[path] }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let path = request.url?.path ?? ""
        if let stream = request.httpBodyStream {
            stream.open()
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                if read <= 0 { break }
                data.append(buffer, count: read)
            }
            stream.close()
            Self.state.withLock { $0.bodies[path] = data }
        } else if let body = request.httpBody {
            Self.state.withLock { $0.bodies[path] = body }
        }
        Self.state.withLock { $0.methods[path] = request.httpMethod }
        let stub = Self.state.withLock { $0.responses[path] }
            ?? StubbedResponse(status: 404, body: "{}")
        let response = HTTPURLResponse(url: request.url!, statusCode: stub.status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(stub.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("SoulSync request client", .serialized)
struct SoulSyncClientTests {
    private func client() -> SoulSyncClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SoulSyncStubProtocol.self]
        return SoulSyncClient(
            urlString: "http://soulsync.invalid:8008",
            apiKey: "fixture-key",
            session: URLSession(configuration: config)
        )!
    }

    private func sampleTrack() throws -> SoulSyncSearchTrack {
        try JSONDecoder().decode(SoulSyncSearchTrack.self, from: Data("""
        {
          "id": "62743725",
          "name": "Take Time",
          "artists": ["The Books"],
          "album": "The Lemon of Pink",
          "duration_ms": 216000
        }
        """.utf8))
    }

    @Test func addToWishlistPostsTrackDataAndAcceptsCreated() async throws {
        SoulSyncStubProtocol.reset()
        SoulSyncStubProtocol.stub(
            "/api/v1/wishlist",
            status: 201,
            body: """
            {"success":true,"data":{"message":"Track added to wishlist.","created":true,"track":{"id":1}},"error":null,"pagination":null}
            """
        )

        try await client().addToWishlist(try sampleTrack())

        #expect(SoulSyncStubProtocol.method(for: "/api/v1/wishlist") == "POST")
        let body = try #require(SoulSyncStubProtocol.requestBody(for: "/api/v1/wishlist"))
        let object = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(object["source_type"] as? String == "api")
        let trackData = try #require(object["track_data"] as? [String: Any])
        #expect(trackData["id"] as? String == "62743725")
        #expect(trackData["name"] as? String == "Take Time")
        let artists = try #require(trackData["artists"] as? [[String: Any]])
        #expect(artists.first?["name"] as? String == "The Books")
    }

    @Test func alreadyOnWishlistConflictIsTreatedAsSuccess() async throws {
        SoulSyncStubProtocol.reset()
        SoulSyncStubProtocol.stub(
            "/api/v1/wishlist",
            status: 409,
            body: """
            {"success":false,"data":null,"error":{"code":"CONFLICT","message":"Track may already be in wishlist."},"pagination":null}
            """
        )

        try await client().addToWishlist(try sampleTrack())
    }

    @Test func alreadyOnWishlistRefreshIsTreatedAsSuccess() async throws {
        SoulSyncStubProtocol.reset()
        SoulSyncStubProtocol.stub(
            "/api/v1/wishlist",
            status: 200,
            body: """
            {"success":true,"data":{"message":"Track already on the wishlist; entry updated.","created":false},"error":null,"pagination":null}
            """
        )

        try await client().addToWishlist(try sampleTrack())
    }

    @Test func wishlistAddSurfacesSoulSyncErrorEnvelope() async throws {
        SoulSyncStubProtocol.reset()
        SoulSyncStubProtocol.stub(
            "/api/v1/wishlist",
            status: 400,
            body: """
            {"success":false,"data":null,"error":{"code":"BAD_REQUEST","message":"Missing 'track_data' in body."},"pagination":null}
            """
        )

        do {
            try await client().addToWishlist(try sampleTrack())
            Issue.record("Expected SoulSync to reject the request")
        } catch let error as SoulSyncError {
            #expect(error == .api(code: "BAD_REQUEST", message: "Missing 'track_data' in body."))
            #expect(error.userMessage == "Missing 'track_data' in body.")
            #expect(error.localizedDescription.contains("error 7") == false)
        }
    }
}
