import Foundation
import Testing
@testable import SoulStream

struct SoulSyncEnvelopeTests {
    @Test func decodesSuccessEnvelopeAndPagination() throws {
        let json = """
        {
          "success": true,
          "data": {
            "uptime": "2h 15m 30s",
            "uptime_seconds": 8130,
            "services": { "spotify": true, "soulseek": false }
          },
          "error": null,
          "pagination": {
            "page": 1,
            "limit": 50,
            "total": 347,
            "total_pages": 7,
            "has_next": true,
            "has_prev": false
          }
        }
        """.data(using: .utf8)!

        let envelope = try JSONDecoder().decode(SoulSyncEnvelope<SoulSyncSystemStatus>.self, from: json)
        #expect(envelope.success)
        #expect(envelope.data?.uptimeSeconds == 8130)
        #expect(envelope.data?.services?["spotify"] == true)
        #expect(envelope.pagination?.totalPages == 7)
        #expect(envelope.pagination?.hasNext == true)
    }

    @Test func decodesObjectAndStringErrors() throws {
        let objectJSON = """
        { "success": false, "data": null, "error": { "code": "NOT_FOUND", "message": "Artist 999 not found." }, "pagination": null }
        """.data(using: .utf8)!
        let object = try JSONDecoder().decode(SoulSyncEnvelope<SoulSyncSystemStatus>.self, from: objectJSON)
        #expect(object.success == false)
        #expect(object.error?.code == "NOT_FOUND")

        let stringJSON = """
        { "success": false, "data": null, "error": "reauth_required", "pagination": null }
        """.data(using: .utf8)!
        let string = try JSONDecoder().decode(SoulSyncEnvelope<SoulSyncSystemStatus>.self, from: stringJSON)
        #expect(string.error?.message == "reauth_required")
    }

    @Test func decodesSearchAndWishlistFieldNames() throws {
        let searchJSON = """
        {
          "success": true,
          "data": {
            "tracks": [{
              "id": "2cGxRwrMyEAp8dEbuZaVv6",
              "name": "Around the World",
              "artists": ["Daft Punk"],
              "album": "Homework",
              "duration_ms": 428000,
              "preview_url": "https://example.test/preview",
              "image_url": "https://example.test/image",
              "release_date": "1997-01-17"
            }],
            "source": "spotify"
          },
          "error": null,
          "pagination": null
        }
        """.data(using: .utf8)!
        let search = try JSONDecoder().decode(SoulSyncEnvelope<SoulSyncTrackSearchData>.self, from: searchJSON)
        #expect(search.data?.tracks.first?.durationMs == 428000)
        #expect(search.data?.tracks.first?.imageURL == "https://example.test/image")

        let wishlistJSON = """
        {
          "success": true,
          "data": {
            "tracks": [{
              "id": 15,
              "spotify_track_id": "6LgJvl0Xdtc73RJ1mN1a7Z",
              "track_name": "Paranoid Android",
              "artist_name": "Radiohead",
              "album_name": "OK Computer",
              "failure_reason": "No sources found",
              "retry_count": 3,
              "source_type": "api",
              "profile_id": 1
            }]
          },
          "error": null,
          "pagination": null
        }
        """.data(using: .utf8)!
        let wishlist = try JSONDecoder().decode(SoulSyncEnvelope<SoulSyncWishlistData>.self, from: wishlistJSON)
        #expect(wishlist.data?.tracks.first?.spotifyTrackId == "6LgJvl0Xdtc73RJ1mN1a7Z")
        #expect(wishlist.data?.tracks.first?.removalID == "6LgJvl0Xdtc73RJ1mN1a7Z")
    }

    @Test func decodesNumericErrorCodesAndSurfacesTheServerMessage() throws {
        let json = """
        { "success": false, "data": null, "error": { "code": 7, "message": "Track rejected." }, "pagination": null }
        """.data(using: .utf8)!
        let envelope = try JSONDecoder().decode(SoulSyncEnvelope<SoulSyncSystemStatus>.self, from: json)
        #expect(envelope.success == false)
        #expect(envelope.error?.code == "7")
        #expect(envelope.error?.message == "Track rejected.")
        #expect(SoulSyncError.api(code: envelope.error?.code ?? "", message: envelope.error?.message ?? "").userMessage == "Track rejected.")
    }

    @Test func opaqueNSErrorDescriptionsAreNotShownToUsers() {
        let offline = SoulSyncError.offline
        #expect(offline.localizedDescription.contains("error 7") == false)
        #expect(offline.userMessage == UserFacingError.noNetwork.displayMessage)
        #expect(SoulSyncError.api(code: "BAD_REQUEST", message: "Missing 'track_data' in body.").localizedDescription == "Missing 'track_data' in body.")
        #expect(SoulSyncError.decoding("keyNotFound").localizedDescription.contains("keyNotFound") == false)
    }

    @Test func alreadyOnWishlistConflictsAreRecognized() {
        #expect(SoulSyncError.api(code: "CONFLICT", message: "Track may already be in wishlist.").isAlreadyOnWishlist)
        #expect(SoulSyncError.api(code: "HTTP_409", message: "duplicate").isAlreadyOnWishlist)
        #expect(SoulSyncError.transport("HTTP 409").isAlreadyOnWishlist)
        #expect(SoulSyncError.api(code: "BAD_REQUEST", message: "Missing 'track_data' in body.").isAlreadyOnWishlist == false)
    }

    @Test func wishlistAddPayloadUsesSoulSyncFieldNames() throws {
        let track = try JSONDecoder().decode(SoulSyncSearchTrack.self, from: Data("""
        {
          "id": "62743725",
          "name": "Take Time",
          "artists": ["The Books"],
          "album": "The Lemon of Pink",
          "duration_ms": 216000,
          "popularity": 12,
          "preview_url": "https://example.test/preview",
          "image_url": "https://example.test/image",
          "release_date": "2003-01-01"
        }
        """.utf8))
        let payload = SoulSyncWishlistTrackData(track: track)
        let body = SoulSyncWishlistAddRequest(
            trackData: payload,
            spotifyTrackData: payload,
            failureReason: "Requested from SoulStream",
            sourceType: "api"
        )
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any]
        let object = try #require(encoded)
        #expect(object["source_type"] as? String == "api")
        #expect(object["failure_reason"] as? String == "Requested from SoulStream")
        #expect(object["track_data"] != nil)
        #expect(object["spotify_track_data"] != nil)
        let trackData = try #require(object["track_data"] as? [String: Any])
        #expect(trackData["id"] as? String == "62743725")
        #expect(trackData["name"] as? String == "Take Time")
        #expect(trackData["duration_ms"] as? Int == 216000)
        let artists = try #require(trackData["artists"] as? [[String: Any]])
        #expect(artists.first?["name"] as? String == "The Books")
        let album = try #require(trackData["album"] as? [String: Any])
        #expect(album["name"] as? String == "The Lemon of Pink")
        #expect(album["album_type"] as? String == "album")
    }
}
