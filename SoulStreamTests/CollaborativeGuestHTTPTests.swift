import Foundation
import Testing
import UIKit
@testable import SoulStream

struct CollaborativeGuestHTTPTests {
    @Test func parsesGETRequestWithQueryAndCookies() throws {
        let raw = "GET /api/search?q=night%20drive HTTP/1.1\r\nHost: 192.168.1.20:8741\r\nCookie: soulstream_t=abc123; soulstream_guest=guest-1\r\n\r\n"
        let result = CollaborativeHTTPParser.parse(Data(raw.utf8))
        guard case .request(let request, let consumed) = result else {
            Issue.record("Expected a complete request")
            return
        }
        #expect(consumed == raw.utf8.count)
        #expect(request.method == "GET")
        #expect(request.path == "/api/search")
        #expect(request.query["q"] == "night drive")
        #expect(request.cookie("soulstream_t") == "abc123")
        #expect(request.cookie("soulstream_guest") == "guest-1")
        #expect(CollaborativeGuestToken.extract(from: request) == "abc123")
    }

    @Test func parsesPOSTJSONBody() throws {
        let body = #"{"trackID":"song-1","playNext":true}"#
        let raw = "POST /api/enqueue HTTP/1.1\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nCookie: soulstream_t=tok\r\n\r\n\(body)"
        let result = CollaborativeHTTPParser.parse(Data(raw.utf8))
        guard case .request(let request, _) = result else {
            Issue.record("Expected a complete POST")
            return
        }
        let payload = try #require(CollaborativeGuestAPI.decodeEnqueue(request.body))
        #expect(payload.trackID == "song-1")
        #expect(payload.playNext)
        #expect(CollaborativeGuestToken.extract(from: request) == "tok")
    }

    @Test func waitsForIncompleteHeadersAndBody() {
        let partialHeader = Data("GET / HTTP/1.1\r\nHost: localhost\r\n".utf8)
        #expect(CollaborativeHTTPParser.parse(partialHeader) == .incomplete)

        let partialBody = Data("POST /api/join HTTP/1.1\r\nContent-Length: 12\r\n\r\n{\"name\"".utf8)
        #expect(CollaborativeHTTPParser.parse(partialBody) == .incomplete)
    }

    @Test func rejectsUnsupportedMethodsAndOversizedBodies() {
        let put = Data("PUT / HTTP/1.1\r\n\r\n".utf8)
        #expect(CollaborativeHTTPParser.parse(put) == .invalid)

        let huge = "POST /api/join HTTP/1.1\r\nContent-Length: 20000\r\n\r\n"
        #expect(CollaborativeHTTPParser.parse(Data(huge.utf8)) == .invalid)
    }

    @Test func tokenCheckRequiresExactMatch() {
        #expect(CollaborativeGuestToken.matches("abc123", expected: "abc123"))
        #expect(!CollaborativeGuestToken.matches("abc123", expected: "abc124"))
        #expect(!CollaborativeGuestToken.matches("abc12", expected: "abc123"))
        #expect(!CollaborativeGuestToken.matches(nil, expected: "abc123"))
        #expect(!CollaborativeGuestToken.matches("abc123", expected: ""))
    }

    @Test func tokenPrefersQueryThenHeaderThenCookie() {
        var request = CollaborativeHTTPRequest(
            method: "GET",
            path: "/",
            query: ["t": "from-query"],
            headers: ["x-soulstream-token": "from-header", "cookie": "soulstream_t=from-cookie"],
            body: Data()
        )
        #expect(CollaborativeGuestToken.extract(from: request) == "from-query")
        request.query = [:]
        #expect(CollaborativeGuestToken.extract(from: request) == "from-header")
        request.headers["x-soulstream-token"] = nil
        #expect(CollaborativeGuestToken.extract(from: request) == "from-cookie")
    }

    @Test func prefersEn0WiFiOverHotspotUnlessAsked() {
        let interfaces = [
            CollaborativeNetworkInterface(name: "lo0", ipv4: "127.0.0.1"),
            CollaborativeNetworkInterface(name: "pdp_ip0", ipv4: "10.8.0.2"),
            CollaborativeNetworkInterface(name: "awdl0", ipv4: "169.254.1.1"),
            CollaborativeNetworkInterface(name: "bridge100", ipv4: "172.20.10.1"),
            CollaborativeNetworkInterface(name: "en0", ipv4: "192.168.4.20")
        ]
        let wifi = CollaborativeLANAddressSelector.select(from: interfaces)
        #expect(wifi?.ipv4 == "192.168.4.20")
        #expect(wifi?.kind == .wifi)

        let hotspot = CollaborativeLANAddressSelector.select(from: interfaces, preferHotspot: true)
        #expect(hotspot?.ipv4 == "172.20.10.1")
        #expect(hotspot?.kind == .hotspot)
    }

    @Test func usesHotspotWhenWiFiIsMissing() {
        let interfaces = [
            CollaborativeNetworkInterface(name: "bridge100", ipv4: "172.20.10.1"),
            CollaborativeNetworkInterface(name: "pdp_ip0", ipv4: "10.1.2.3")
        ]
        let selected = CollaborativeLANAddressSelector.select(from: interfaces)
        #expect(selected?.interfaceName == "bridge100")
        #expect(selected?.ipv4 == "172.20.10.1")
        #expect(CollaborativeLANAddressSelector.isHotspotIPv4("172.20.10.1"))
        #expect(!CollaborativeLANAddressSelector.isPrivateIPv4("8.8.8.8"))
    }

    @Test func sessionJSONOmitsCredentialsAndUsesTrackIDs() throws {
        let track = CollaborativeTrack(
            song: DisplayableSong(
                id: "song-9",
                title: "Night Drive",
                artist: "Guest",
                albumId: "album-1",
                albumName: "Road",
                artistId: nil,
                genre: nil,
                duration: 201,
                trackNumber: 1,
                isDownloaded: false,
                coverArtId: "cover-secret",
                audioFormat: nil,
                replayGainTrackGain: nil,
                replayGainTrackPeak: nil,
                replayGainAlbumGain: nil,
                replayGainAlbumPeak: nil,
                replayGainBaseGain: nil,
                replayGainFallbackGain: nil,
                aurralFile: nil
            )
        )
        let snapshot = CollaborativeSnapshot(
            sessionID: "sess",
            hostName: "Josh",
            nowPlaying: track,
            queue: [track],
            currentIndex: 0,
            isPlaying: true,
            allowsGuestControls: true,
            guestNames: ["Passenger"]
        )
        let payload = CollaborativeGuestAPI.sessionPayload(
            snapshot: snapshot,
            sessionID: "sess",
            hostName: "Josh",
            guestID: "g1",
            guestName: "Passenger",
            status: CollaborativeGuestAPI.approved,
            message: nil
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(payload)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["sessionID"] as? String == "sess")
        #expect(object["status"] as? String == "approved")
        #expect(object["isPlaying"] as? Bool == true)
        let nowPlaying = try #require(object["nowPlaying"] as? [String: Any])
        #expect(nowPlaying["id"] as? String == "song-9")
        #expect(nowPlaying["title"] as? String == "Night Drive")
        #expect(nowPlaying["hasArtwork"] as? Bool == true)
        #expect(nowPlaying["coverArtId"] == nil)
        #expect(nowPlaying["coverArtID"] == nil)
        #expect(!CollaborativeGuestAPI.jsonContainsCredentialLeak(data))
        #expect(CollaborativeGuestAPI.artworkPath(for: "song-9") == "/api/artwork/song-9")
        #expect(!CollaborativeGuestAPI.artworkPath(for: "song-9").contains("t="))
    }

    @Test func browserJoinURLAndHTTPParseStayAligned() throws {
        let url = try #require(
            CollaborativeBrowserJoinLink.url(
                host: "172.20.10.1",
                port: 8741,
                token: "tok123",
                sessionID: "sess",
                peerName: "Car Phone",
                pin: "0421"
            )
        )
        #expect(url.scheme == "http")
        #expect(url.host == "172.20.10.1")
        #expect(url.port == 8741)
        let parsed = try #require(CollaborativeJoinLink.parseAny(url))
        #expect(parsed.token == "tok123")
        #expect(parsed.sessionID == "sess")
        #expect(parsed.peerName == "Car Phone")
        #expect(parsed.pin == "0421")
    }

    @Test func qrImageFitsCarPlayTargetSize() throws {
        let image = try #require(
            QRCodeGenerator.image(
                from: "http://172.20.10.1:8741/?t=abc123",
                fitting: CGSize(width: 180, height: 180)
            )
        )
        #expect(image.size.width == 180)
        #expect(image.size.height == 180)
    }

    @Test func wifiQRPayloadUsesOnlyHostTypedCredentials() {
        #expect(CollaborativeBrowserJoinLink.wifiQRPayload(ssid: "", password: "secret") == nil)
        #expect(
            CollaborativeBrowserJoinLink.wifiQRPayload(ssid: "Josh Hotspot", password: "p;ass")
                == "WIFI:T:WPA;S:Josh Hotspot;P:p\\;ass;;"
        )
    }
}
