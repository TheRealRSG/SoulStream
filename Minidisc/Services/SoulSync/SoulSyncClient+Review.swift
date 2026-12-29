import Foundation

extension SoulSyncClient {
    func reviewQueueSummary() async throws -> SoulSyncReviewQueueSummary {
        try await getWeb(path: "/api/review-queue/summary")
    }

    func quarantineEntries() async throws -> [SoulSyncQuarantineEntry] {
        let list: SoulSyncQuarantineList = try await getWeb(path: "/api/quarantine/list")
        return list.entries
    }

    func approveQuarantine(id: String) async throws {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        try await postWeb(
            path: "/api/quarantine/\(encoded)/approve",
            body: SoulSyncQuarantineApproveRequest(removeSiblings: true),
            auth: .sessionPreferred
        )
    }

    func denyQuarantine(id: String) async throws {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        try await deleteWeb(
            path: "/api/quarantine/\(encoded)",
            query: [URLQueryItem(name: "siblings", value: "1")],
            auth: .sessionPreferred
        )
    }

    func unifiedDownloads(limit: Int = 300) async throws -> [SoulSyncUnifiedDownload] {
        let data: SoulSyncUnifiedDownloads = try await getWeb(
            path: "/api/downloads/all",
            query: [URLQueryItem(name: "limit", value: String(limit))]
        )
        return data.downloads
    }

    func approveVerification(historyID: Int) async throws {
        try await postWebIgnoringBody(path: "/api/verification/\(historyID)/approve", auth: .sessionPreferred)
    }

    func denyVerification(historyID: Int) async throws {
        try await postWebIgnoringBody(path: "/api/verification/\(historyID)/delete", auth: .sessionPreferred)
    }

    func pendingMusicRequests() async throws -> SoulSyncMusicRequestsList {
        try await getWeb(
            path: "/api/requests/music",
            query: [URLQueryItem(name: "status", value: "pending")]
        )
    }

    func awaitingRequests() async throws -> SoulSyncAwaitingList {
        try await getWeb(path: "/api/requests/awaiting")
    }

    func approveMusicRequest(profileID: Int, key: String) async throws {
        try await postWeb(
            path: "/api/requests/music/approve",
            body: SoulSyncMusicRequestAction(profileId: profileID, key: key, response: nil)
        )
    }

    func declineMusicRequest(profileID: Int, key: String) async throws {
        try await postWeb(
            path: "/api/requests/music/decline",
            body: SoulSyncMusicRequestAction(profileId: profileID, key: key, response: nil)
        )
    }

    func releaseMusicRequestToAuto(profileID: Int, key: String) async throws {
        try await postWeb(
            path: "/api/requests/music/awaiting/auto",
            body: SoulSyncMusicRequestAction(profileId: profileID, key: key, response: nil)
        )
    }

    func approveMusicVideoRequest(id: Int) async throws {
        try await postWebIgnoringBody(path: "/api/requests/music/videos/\(id)/approve")
    }

    func declineMusicVideoRequest(id: Int) async throws {
        try await postWeb(
            path: "/api/requests/music/videos/\(id)/decline",
            body: SoulSyncOptionalResponse(response: nil)
        )
    }

    func approveMediaRequest(id: Int) async throws {
        try await postWebIgnoringBody(path: "/api/requests/media/\(id)/approve")
    }

    func declineMediaRequest(id: Int) async throws {
        try await postWeb(
            path: "/api/requests/media/\(id)/decline",
            body: SoulSyncOptionalResponse(response: nil)
        )
    }

    func releaseMediaRequestToAuto(id: Int) async throws {
        try await postWebIgnoringBody(path: "/api/requests/media/\(id)/auto")
    }

    func importInbox() async throws -> SoulSyncImportInbox {
        try await getWeb(path: "/api/import/inbox")
    }

    func approveImport(historyID: Int) async throws {
        try await postWebIgnoringBody(path: "/api/auto-import/approve/\(historyID)")
    }

    func retryImport(historyID: Int) async throws {
        try await postWebIgnoringBody(path: "/api/auto-import/retry/\(historyID)")
    }

    func rejectImport(historyID: Int) async throws {
        try await postWebIgnoringBody(path: "/api/auto-import/reject/\(historyID)")
    }

    func approveReviewItem(_ item: SoulSyncReviewItem) async throws {
        switch item.kind {
        case .quarantine:
            guard let id = item.quarantineID else { throw SoulSyncError.decoding("Missing quarantine id.") }
            try await approveQuarantine(id: id)
        case .unverified:
            guard let id = item.historyID else { throw SoulSyncError.decoding("Missing history id.") }
            try await approveVerification(historyID: id)
        case .musicRequest:
            guard let profileID = item.requestProfileID, let key = item.requestKey else {
                throw SoulSyncError.decoding("Missing music request key.")
            }
            try await approveMusicRequest(profileID: profileID, key: key)
        case .musicVideoRequest:
            guard let id = item.requestID else { throw SoulSyncError.decoding("Missing music video request id.") }
            try await approveMusicVideoRequest(id: id)
        case .mediaRequest:
            guard let id = item.requestID else { throw SoulSyncError.decoding("Missing media request id.") }
            try await approveMediaRequest(id: id)
        case .awaitingMusic:
            guard let profileID = item.requestProfileID, let key = item.requestKey else {
                throw SoulSyncError.decoding("Missing awaiting request key.")
            }
            try await releaseMusicRequestToAuto(profileID: profileID, key: key)
        case .awaitingMedia:
            guard let id = item.requestID else { throw SoulSyncError.decoding("Missing awaiting media request id.") }
            try await releaseMediaRequestToAuto(id: id)
        case .wishlistFailure:
            guard let removalID = item.wishlistRemovalID else {
                throw SoulSyncError.decoding("Missing wishlist track id.")
            }
            try await processWishlist(trackIDs: [removalID])
        case .importInbox:
            guard let id = item.importHistoryID else { throw SoulSyncError.decoding("Missing import id.") }
            if item.importStatus == "needs_review" {
                try await approveImport(historyID: id)
            } else {
                try await retryImport(historyID: id)
            }
        }
    }

    func denyReviewItem(_ item: SoulSyncReviewItem) async throws {
        switch item.kind {
        case .quarantine:
            guard let id = item.quarantineID else { throw SoulSyncError.decoding("Missing quarantine id.") }
            try await denyQuarantine(id: id)
        case .unverified:
            guard let id = item.historyID else { throw SoulSyncError.decoding("Missing history id.") }
            try await denyVerification(historyID: id)
        case .musicRequest:
            guard let profileID = item.requestProfileID, let key = item.requestKey else {
                throw SoulSyncError.decoding("Missing music request key.")
            }
            try await declineMusicRequest(profileID: profileID, key: key)
        case .musicVideoRequest:
            guard let id = item.requestID else { throw SoulSyncError.decoding("Missing music video request id.") }
            try await declineMusicVideoRequest(id: id)
        case .mediaRequest:
            guard let id = item.requestID else { throw SoulSyncError.decoding("Missing media request id.") }
            try await declineMediaRequest(id: id)
        case .awaitingMusic, .awaitingMedia:
            throw SoulSyncError.api(
                code: "UNSUPPORTED",
                message: "SoulSync has no decline route for a request that is waiting for a release pick."
            )
        case .wishlistFailure:
            guard let removalID = item.wishlistRemovalID else {
                throw SoulSyncError.decoding("Missing wishlist track id.")
            }
            try await removeFromWishlist(id: removalID)
        case .importInbox:
            guard let id = item.importHistoryID else { throw SoulSyncError.decoding("Missing import id.") }
            try await rejectImport(historyID: id)
        }
    }
}
