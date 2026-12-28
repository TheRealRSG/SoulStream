import Foundation
import Testing
@testable import Minidisc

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
}
