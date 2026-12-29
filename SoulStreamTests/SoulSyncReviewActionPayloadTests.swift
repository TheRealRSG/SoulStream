import Foundation
import Testing
@testable import SoulStream

struct SoulSyncReviewActionPayloadTests {
    @Test func encodesQuarantineApproveWithSiblingCleanup() throws {
        let data = try JSONEncoder().encode(SoulSyncQuarantineApproveRequest(removeSiblings: true))
        let object = try jsonObject(data)
        #expect(object["remove_siblings"] as? Bool == true)
        #expect(object.count == 1)
    }

    @Test func encodesMusicRequestApproveAndDeclineBodies() throws {
        let body = SoulSyncMusicRequestAction(profileId: 2, key: "album:radiohead|ok computer", response: nil)
        let object = try jsonObject(JSONEncoder().encode(body))
        #expect(object["profile_id"] as? Int == 2)
        #expect(object["key"] as? String == "album:radiohead|ok computer")
        #expect(object["response"] == nil || object["response"] is NSNull)
    }

    @Test func encodesOptionalDeclineResponse() throws {
        let object = try jsonObject(JSONEncoder().encode(SoulSyncOptionalResponse(response: "Not a match")))
        #expect(object["response"] as? String == "Not a match")
    }

    @Test func encodesWishlistRetryTrackIDs() throws {
        let object = try jsonObject(JSONEncoder().encode(SoulSyncWishlistProcessRequest(trackIds: ["abc123"])))
        #expect(object["track_ids"] as? [String] == ["abc123"])
    }

    @Test func reviewItemsCarryTheActionIdentifiersEachRouteNeeds() throws {
        let quarantineJSON = """
        { "id": "q1", "expected_track": "Airbag", "expected_artist": "Radiohead", "trigger": "integrity", "reason": "truncated" }
        """.data(using: .utf8)!
        let quarantine = try JSONDecoder().decode(SoulSyncQuarantineEntry.self, from: quarantineJSON)

        let downloadJSON = """
        { "task_id": "history-5", "title": "Airbag", "artist": "Radiohead", "verification_status": "unverified", "history_id": 5 }
        """.data(using: .utf8)!
        let download = try JSONDecoder().decode(SoulSyncUnifiedDownload.self, from: downloadJSON)

        let musicJSON = """
        { "key": "track:xyz", "profile_id": 4, "title": "Airbag", "artist": "Radiohead" }
        """.data(using: .utf8)!
        let music = try JSONDecoder().decode(SoulSyncMusicRequestGroup.self, from: musicJSON)

        let items = SoulSyncReviewCatalog.items(
            quarantine: [quarantine],
            downloads: [download],
            pendingMusic: [music],
            pendingVideos: [],
            pendingMedia: [],
            awaitingMusic: [music],
            awaitingMedia: [],
            wishlist: [],
            imports: []
        )

        let quarantineItem = try #require(items.first { $0.kind == .quarantine })
        #expect(quarantineItem.quarantineID == "q1")
        #expect(quarantineItem.approveTitle == "Use Anyway")
        #expect(quarantineItem.denyConfirmTitle != nil)

        let unverified = try #require(items.first { $0.kind == .unverified })
        #expect(unverified.historyID == 5)
        #expect(unverified.denyConfirmMessage?.contains("cannot be undone") == true)

        let pending = try #require(items.first { $0.kind == .musicRequest })
        #expect(pending.requestProfileID == 4)
        #expect(pending.requestKey == "track:xyz")

        let awaiting = try #require(items.first { $0.kind == .awaitingMusic })
        #expect(awaiting.approveTitle == "Approve")
        #expect(awaiting.denyTitle == nil)
    }

    private func jsonObject(_ data: Data) throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: data)
        return try #require(object as? [String: Any])
    }
}
