import Foundation
import Testing
@testable import SoulStream

struct SoulSyncReviewDecodingTests {
    @Test func decodesQuarantineList() throws {
        let json = """
        {
          "success": true,
          "total": 1,
          "entries": [{
            "id": "1710000000_song.flac",
            "filename": "1710000000_song.flac.quarantined",
            "original_filename": "song.flac",
            "reason": "AcoustID fingerprint did not match",
            "expected_track": "Paranoid Android",
            "expected_artist": "Radiohead",
            "trigger": "acoustid",
            "quality": "FLAC 16-bit",
            "has_full_context": true,
            "expected_length_s": 386.0,
            "actual_length_s": 240.5
          }]
        }
        """.data(using: .utf8)!

        let list = try JSONDecoder().decode(SoulSyncQuarantineList.self, from: json)
        let entry = try #require(list.entries.first)
        #expect(entry.id == "1710000000_song.flac")
        #expect(entry.title == "Paranoid Android")
        #expect(entry.artistLine == "Radiohead")
        #expect(entry.reasonLine.contains("AcoustID mismatch"))
        #expect(entry.reasonLine.contains("AcoustID fingerprint did not match"))
    }

    @Test func decodesUnverifiedDownloadRows() throws {
        let json = """
        {
          "success": true,
          "downloads": [{
            "task_id": "history-42",
            "title": "Karma Police",
            "artist": "Radiohead",
            "album": "OK Computer",
            "status": "completed",
            "verification_status": "unverified",
            "history_id": 42,
            "acoustid_result": "fail",
            "expected_title": "Karma Police",
            "got_title": "Karma Police"
          }, {
            "task_id": "live-1",
            "title": "Still downloading",
            "status": "downloading",
            "verification_status": null,
            "history_id": null
          }]
        }
        """.data(using: .utf8)!

        let payload = try JSONDecoder().decode(SoulSyncUnifiedDownloads.self, from: json)
        #expect(payload.downloads.count == 2)
        let review = payload.downloads.filter(\.needsReview)
        #expect(review.count == 1)
        #expect(review.first?.historyId == 42)
        #expect(review.first?.reasonLine.contains("AcoustID fail") == true)
    }

    @Test func decodesHistoryIDFromString() throws {
        let json = """
        { "task_id": "history-7", "title": "X", "verification_status": "force_imported", "history_id": "7" }
        """.data(using: .utf8)!
        let row = try JSONDecoder().decode(SoulSyncUnifiedDownload.self, from: json)
        #expect(row.historyId == 7)
        #expect(row.needsReview)
        #expect(row.reasonLine.contains("Force-imported"))
    }

    @Test func decodesPendingMusicRequests() throws {
        let json = """
        {
          "success": true,
          "pending": [{
            "key": "album:radiohead|ok computer",
            "profile_id": 2,
            "requester_name": "Sam",
            "kind": "album",
            "title": "OK Computer",
            "artist": "Radiohead",
            "album": "OK Computer",
            "track_count": 12,
            "status": "pending"
          }],
          "pending_videos": [{
            "id": 9,
            "profile_id": 2,
            "title": "Karma Police",
            "channel": "Radiohead",
            "status": "pending"
          }],
          "pending_media": [{
            "id": 4,
            "profile_id": 3,
            "kind": "audiobook",
            "title": "Project Hail Mary",
            "status": "pending"
          }],
          "moderator": false,
          "awaiting": 1
        }
        """.data(using: .utf8)!

        let list = try JSONDecoder().decode(SoulSyncMusicRequestsList.self, from: json)
        #expect(list.pending.first?.key == "album:radiohead|ok computer")
        #expect(list.pending.first?.profileId == 2)
        #expect(list.pendingVideos.first?.id == 9)
        #expect(list.pendingMedia.first?.title == "Project Hail Mary")
        #expect(list.awaiting == 1)
    }

    @Test func decodesAwaitingRequests() throws {
        let json = """
        {
          "success": true,
          "music": [{
            "key": "track:abc",
            "profile_id": 1,
            "title": "Let Down",
            "artist": "Radiohead",
            "status": "awaiting_selection"
          }],
          "media": [{
            "id": 11,
            "kind": "audiobook",
            "title": "Dune",
            "status": "awaiting_selection"
          }]
        }
        """.data(using: .utf8)!

        let list = try JSONDecoder().decode(SoulSyncAwaitingList.self, from: json)
        #expect(list.music.first?.title == "Let Down")
        #expect(list.media.first?.id == 11)
    }

    @Test func decodesImportInboxNeedsReview() throws {
        let json = """
        {
          "success": true,
          "scanning": false,
          "items": [{
            "history_id": 18,
            "name": "OK Computer",
            "artist": "Radiohead",
            "status": "needs_review",
            "error_message": null,
            "folder_path": "/import/OK Computer"
          }, {
            "history_id": 19,
            "name": "Unknown",
            "status": "imported"
          }]
        }
        """.data(using: .utf8)!

        let inbox = try JSONDecoder().decode(SoulSyncImportInbox.self, from: json)
        let review = inbox.items.filter(\.needsReview)
        #expect(review.count == 1)
        #expect(review.first?.historyId == 18)
        #expect(review.first?.reasonLine.contains("waiting for approval") == true)
    }

    @Test func decodesWebErrorString() throws {
        let json = """
        { "success": false, "error": "Admin access required" }
        """.data(using: .utf8)!
        let status = try JSONDecoder().decode(SoulSyncWebStatus.self, from: json)
        #expect(status.success == false)
        #expect(status.errorMessage == "Admin access required")
        #expect(SoulSyncClient.serverErrorMessage(from: json) == "Admin access required")
    }

    @Test func catalogsFailedWishlistWithoutTreatingFreshRequestsAsFailures() throws {
        let failed = SoulSyncWishlistTrack(
            id: 1,
            spotifyTrackId: "abc",
            trackName: "Airbag",
            artistName: "Radiohead",
            albumName: "OK Computer",
            failureReason: "No sources found",
            retryCount: 3,
            lastAttempted: "2026-03-03T15:30:00",
            dateAdded: nil,
            sourceType: "api",
            profileId: 1
        )
        let fresh = SoulSyncWishlistTrack(
            id: 2,
            spotifyTrackId: "def",
            trackName: "Lucky",
            artistName: "Radiohead",
            albumName: "OK Computer",
            failureReason: "Requested from SoulStream",
            retryCount: 0,
            lastAttempted: nil,
            dateAdded: nil,
            sourceType: "api",
            profileId: 1
        )
        #expect(SoulSyncReviewCatalog.isFailedWishlist(failed))
        #expect(SoulSyncReviewCatalog.isFailedWishlist(fresh) == false)

        let items = SoulSyncReviewCatalog.items(
            quarantine: [],
            downloads: [],
            pendingMusic: [],
            pendingVideos: [],
            pendingMedia: [],
            awaitingMusic: [],
            awaitingMedia: [],
            wishlist: [failed, fresh],
            imports: []
        )
        #expect(items.count == 1)
        #expect(items.first?.approveTitle == "Retry")
        #expect(items.first?.denyTitle == "Deny")
    }
}
