import Foundation

// MARK: - Flexible JSON helpers

nonisolated enum SoulSyncJSON {
    static func int<K: CodingKey>(_ container: KeyedDecodingContainer<K>, forKey key: K) -> Int? {
        if let value = try? container.decodeIfPresent(Int.self, forKey: key) { return value }
        if let value = try? container.decodeIfPresent(String.self, forKey: key) { return Int(value) }
        if let value = try? container.decodeIfPresent(Double.self, forKey: key) { return Int(value) }
        return nil
    }

    static func string<K: CodingKey>(_ container: KeyedDecodingContainer<K>, forKey key: K) -> String? {
        if let value = try? container.decodeIfPresent(String.self, forKey: key) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let value = try? container.decodeIfPresent(Int.self, forKey: key) { return String(value) }
        return nil
    }
}

/// Web UI routes answer `{success, error}` at the top level. `error` is usually a string.
nonisolated struct SoulSyncWebStatus: Decodable, Sendable {
    let success: Bool
    let errorMessage: String?

    enum CodingKeys: String, CodingKey {
        case success, error, message
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        success = try container.decodeIfPresent(Bool.self, forKey: .success) ?? true
        if let text = try? container.decodeIfPresent(String.self, forKey: .error) {
            errorMessage = text
        } else if let object = try? container.decodeIfPresent(SoulSyncAPIErrorBody.self, forKey: .error) {
            errorMessage = object.message
        } else {
            errorMessage = try container.decodeIfPresent(String.self, forKey: .message)
        }
    }
}

// MARK: - Quarantine

nonisolated struct SoulSyncQuarantineList: Decodable, Sendable {
    let entries: [SoulSyncQuarantineEntry]
    let total: Int?
}

nonisolated struct SoulSyncQuarantineEntry: Decodable, Sendable, Equatable, Identifiable, Hashable {
    let id: String
    let filename: String?
    let originalFilename: String?
    let reason: String?
    let expectedTrack: String?
    let expectedArtist: String?
    let trigger: String?
    let quality: String?
    let sourceFilename: String?
    let hasFullContext: Bool?
    let expectedLengthS: Double?
    let actualLengthS: Double?

    enum CodingKeys: String, CodingKey {
        case id, filename, reason, trigger, quality
        case originalFilename = "original_filename"
        case expectedTrack = "expected_track"
        case expectedArtist = "expected_artist"
        case sourceFilename = "source_filename"
        case hasFullContext = "has_full_context"
        case expectedLengthS = "expected_length_s"
        case actualLengthS = "actual_length_s"
    }

    var title: String {
        if let expectedTrack, !expectedTrack.isEmpty { return expectedTrack }
        return originalFilename ?? filename ?? id
    }

    var artistLine: String { expectedArtist ?? "" }

    var reasonLine: String {
        var parts: [String] = []
        if let trigger, !trigger.isEmpty, trigger != "unknown" {
            parts.append(Self.triggerLabel(trigger))
        }
        if let reason, !reason.isEmpty { parts.append(reason) }
        if let expectedLengthS, let actualLengthS {
            parts.append(String(format: "Length %.0fs vs %.0fs expected", actualLengthS, expectedLengthS))
        }
        if parts.isEmpty { return "Quarantined after an automatic check failed." }
        return parts.joined(separator: " · ")
    }

    static func triggerLabel(_ trigger: String) -> String {
        switch trigger {
        case "acoustid", "acoustid_unverified": return "AcoustID mismatch"
        case "integrity": return "Integrity check failed"
        case "bit_depth", "quality": return "Quality check failed"
        case "duration": return "Duration mismatch"
        case "artist": return "Artist filter rejected the file"
        default: return trigger.replacingOccurrences(of: "_", with: " ")
        }
    }
}

nonisolated struct SoulSyncQuarantineApproveRequest: Encodable, Sendable, Equatable {
    let removeSiblings: Bool

    enum CodingKeys: String, CodingKey {
        case removeSiblings = "remove_siblings"
    }
}

// MARK: - Unverified / force-imported downloads

nonisolated struct SoulSyncUnifiedDownloads: Decodable, Sendable {
    let downloads: [SoulSyncUnifiedDownload]
}

nonisolated struct SoulSyncUnifiedDownload: Decodable, Sendable, Equatable, Identifiable, Hashable {
    let taskId: String
    let title: String?
    let artist: String?
    let album: String?
    let status: String?
    let error: String?
    let verificationStatus: String?
    let historyId: Int?
    let acoustidResult: String?
    let expectedTitle: String?
    let gotTitle: String?

    var id: String { historyId.map { "history-\($0)" } ?? taskId }

    enum CodingKeys: String, CodingKey {
        case title, artist, album, status, error
        case taskId = "task_id"
        case verificationStatus = "verification_status"
        case historyId = "history_id"
        case acoustidResult = "acoustid_result"
        case expectedTitle = "expected_title"
        case gotTitle = "got_title"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        taskId = try container.decodeIfPresent(String.self, forKey: .taskId) ?? ""
        title = try container.decodeIfPresent(String.self, forKey: .title)
        artist = try container.decodeIfPresent(String.self, forKey: .artist)
        album = try container.decodeIfPresent(String.self, forKey: .album)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        error = try container.decodeIfPresent(String.self, forKey: .error)
        verificationStatus = try container.decodeIfPresent(String.self, forKey: .verificationStatus)
        historyId = SoulSyncJSON.int(container, forKey: .historyId)
        acoustidResult = try container.decodeIfPresent(String.self, forKey: .acoustidResult)
        expectedTitle = try container.decodeIfPresent(String.self, forKey: .expectedTitle)
        gotTitle = try container.decodeIfPresent(String.self, forKey: .gotTitle)
    }

    var needsReview: Bool {
        guard historyId != nil else { return false }
        return verificationStatus == "unverified" || verificationStatus == "force_imported"
    }

    var reasonLine: String {
        if verificationStatus == "force_imported" {
            return "Force-imported after retries; AcoustID did not hard-confirm the file."
        }
        if let acoustidResult, !acoustidResult.isEmpty {
            return "Imported unverified (AcoustID \(acoustidResult))."
        }
        if let expectedTitle, let gotTitle, expectedTitle != gotTitle, !gotTitle.isEmpty {
            return "Imported unverified. Asked for \(expectedTitle); file looks like \(gotTitle)."
        }
        return "Imported unverified. AcoustID could not confirm this file."
    }
}

nonisolated struct SoulSyncReviewQueueSummary: Decodable, Sendable, Equatable {
    let quarantine: Int?
    let unverified: Int?
    let total: Int?
}

// MARK: - Music / media requests

nonisolated struct SoulSyncMusicRequestsList: Decodable, Sendable {
    let pending: [SoulSyncMusicRequestGroup]
    let pendingVideos: [SoulSyncMusicVideoRequest]
    let pendingMedia: [SoulSyncMediaRequest]
    let moderator: Bool?
    let awaiting: Int?

    enum CodingKeys: String, CodingKey {
        case pending, moderator, awaiting
        case pendingVideos = "pending_videos"
        case pendingMedia = "pending_media"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pending = try container.decodeIfPresent([SoulSyncMusicRequestGroup].self, forKey: .pending) ?? []
        pendingVideos = try container.decodeIfPresent([SoulSyncMusicVideoRequest].self, forKey: .pendingVideos) ?? []
        pendingMedia = try container.decodeIfPresent([SoulSyncMediaRequest].self, forKey: .pendingMedia) ?? []
        moderator = try container.decodeIfPresent(Bool.self, forKey: .moderator)
        awaiting = try container.decodeIfPresent(Int.self, forKey: .awaiting)
    }
}

nonisolated struct SoulSyncAwaitingList: Decodable, Sendable {
    let music: [SoulSyncMusicRequestGroup]
    let media: [SoulSyncMediaRequest]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        music = try container.decodeIfPresent([SoulSyncMusicRequestGroup].self, forKey: .music) ?? []
        media = try container.decodeIfPresent([SoulSyncMediaRequest].self, forKey: .media) ?? []
    }

    enum CodingKeys: String, CodingKey {
        case music, media
    }
}

nonisolated struct SoulSyncMusicRequestGroup: Decodable, Sendable, Equatable, Identifiable, Hashable {
    let key: String
    let profileId: Int
    let requesterName: String?
    let kind: String?
    let title: String
    let artist: String?
    let album: String?
    let trackCount: Int?
    let status: String?
    let createdAt: String?

    var id: String { "\(profileId):\(key)" }

    enum CodingKeys: String, CodingKey {
        case key, kind, title, artist, album, status
        case profileId = "profile_id"
        case requesterName = "requester_name"
        case trackCount = "track_count"
        case createdAt = "created_at"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decode(String.self, forKey: .key)
        profileId = SoulSyncJSON.int(container, forKey: .profileId) ?? 1
        requesterName = try container.decodeIfPresent(String.self, forKey: .requesterName)
        kind = try container.decodeIfPresent(String.self, forKey: .kind)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? "Request"
        artist = try container.decodeIfPresent(String.self, forKey: .artist)
        album = try container.decodeIfPresent(String.self, forKey: .album)
        trackCount = SoulSyncJSON.int(container, forKey: .trackCount)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt)
    }
}

nonisolated struct SoulSyncMusicVideoRequest: Decodable, Sendable, Equatable, Identifiable, Hashable {
    let id: Int
    let profileId: Int?
    let title: String?
    let channel: String?
    let status: String?
    let requesterName: String?

    enum CodingKeys: String, CodingKey {
        case id, title, channel, status
        case profileId = "profile_id"
        case requesterName = "requester_name"
        case videoTitle = "video_title"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = SoulSyncJSON.int(container, forKey: .id) ?? 0
        profileId = SoulSyncJSON.int(container, forKey: .profileId)
        title = try container.decodeIfPresent(String.self, forKey: .title)
            ?? container.decodeIfPresent(String.self, forKey: .videoTitle)
        channel = try container.decodeIfPresent(String.self, forKey: .channel)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        requesterName = try container.decodeIfPresent(String.self, forKey: .requesterName)
    }
}

nonisolated struct SoulSyncMediaRequest: Decodable, Sendable, Equatable, Identifiable, Hashable {
    let id: Int
    let profileId: Int?
    let kind: String?
    let title: String?
    let artist: String?
    let status: String?
    let requesterName: String?
    let itemKey: String?

    enum CodingKeys: String, CodingKey {
        case id, kind, title, artist, status
        case profileId = "profile_id"
        case requesterName = "requester_name"
        case itemKey = "item_key"
        case name, subtitle
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = SoulSyncJSON.int(container, forKey: .id) ?? 0
        profileId = SoulSyncJSON.int(container, forKey: .profileId)
        kind = try container.decodeIfPresent(String.self, forKey: .kind)
        title = try container.decodeIfPresent(String.self, forKey: .title)
            ?? container.decodeIfPresent(String.self, forKey: .name)
        artist = try container.decodeIfPresent(String.self, forKey: .artist)
            ?? container.decodeIfPresent(String.self, forKey: .subtitle)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        requesterName = try container.decodeIfPresent(String.self, forKey: .requesterName)
        itemKey = try container.decodeIfPresent(String.self, forKey: .itemKey)
    }
}

nonisolated struct SoulSyncMusicRequestAction: Encodable, Sendable, Equatable {
    let profileId: Int
    let key: String
    let response: String?

    enum CodingKeys: String, CodingKey {
        case key, response
        case profileId = "profile_id"
    }
}

nonisolated struct SoulSyncOptionalResponse: Encodable, Sendable, Equatable {
    let response: String?
}

// MARK: - Import inbox

nonisolated struct SoulSyncImportInbox: Decodable, Sendable {
    let items: [SoulSyncImportInboxItem]
    let scanning: Bool?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        items = try container.decodeIfPresent([SoulSyncImportInboxItem].self, forKey: .items) ?? []
        scanning = try container.decodeIfPresent(Bool.self, forKey: .scanning)
    }

    enum CodingKeys: String, CodingKey {
        case items, scanning
    }
}

nonisolated struct SoulSyncImportInboxItem: Decodable, Sendable, Equatable, Identifiable, Hashable {
    let historyId: Int?
    let name: String?
    let artist: String?
    let status: String?
    let errorMessage: String?
    let folderPath: String?
    let kind: String?

    var id: String {
        if let historyId { return "import-\(historyId)" }
        return folderPath ?? name ?? "import-unknown"
    }

    enum CodingKeys: String, CodingKey {
        case name, artist, status, kind
        case historyId = "history_id"
        case errorMessage = "error_message"
        case folderPath = "folder_path"
        case guessedName = "guessed_name"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        historyId = SoulSyncJSON.int(container, forKey: .historyId)
        name = try container.decodeIfPresent(String.self, forKey: .name)
            ?? container.decodeIfPresent(String.self, forKey: .guessedName)
        artist = try container.decodeIfPresent(String.self, forKey: .artist)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        errorMessage = try container.decodeIfPresent(String.self, forKey: .errorMessage)
        folderPath = try container.decodeIfPresent(String.self, forKey: .folderPath)
        kind = try container.decodeIfPresent(String.self, forKey: .kind)
    }

    var needsReview: Bool {
        guard historyId != nil else { return false }
        switch status {
        case "needs_review", "needs_identify", "failed", "partial": return true
        default: return false
        }
    }

    var reasonLine: String {
        if let errorMessage, !errorMessage.isEmpty { return errorMessage }
        switch status {
        case "needs_review": return "Auto-import matched this folder and is waiting for approval."
        case "needs_identify": return "Auto-import could not identify this folder."
        case "failed": return "Auto-import failed."
        case "partial": return "Auto-import finished with leftover files."
        default: return "Import needs a decision."
        }
    }
}

// MARK: - Unified review row

nonisolated enum SoulSyncReviewKind: String, Sendable, Hashable {
    case quarantine
    case unverified
    case musicRequest
    case musicVideoRequest
    case mediaRequest
    case awaitingMusic
    case awaitingMedia
    case wishlistFailure
    case importInbox
}

nonisolated struct SoulSyncReviewItem: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let kind: SoulSyncReviewKind
    let title: String
    let subtitle: String
    let reason: String
    let approveTitle: String?
    let denyTitle: String?
    let approveConfirmTitle: String?
    let denyConfirmTitle: String?
    let approveConfirmMessage: String?
    let denyConfirmMessage: String?
    let quarantineID: String?
    let historyID: Int?
    let requestProfileID: Int?
    let requestKey: String?
    let requestID: Int?
    let wishlistRemovalID: String?
    let importHistoryID: Int?
    let importStatus: String?

    var canApprove: Bool { approveTitle != nil }
    var canDeny: Bool { denyTitle != nil }
}

nonisolated enum SoulSyncReviewAccess: Equatable, Sendable {
    case unknown
    case allowed
    case denied(String)
}

nonisolated enum SoulSyncReviewCatalog {
    static func items(
        quarantine: [SoulSyncQuarantineEntry],
        downloads: [SoulSyncUnifiedDownload],
        pendingMusic: [SoulSyncMusicRequestGroup],
        pendingVideos: [SoulSyncMusicVideoRequest],
        pendingMedia: [SoulSyncMediaRequest],
        awaitingMusic: [SoulSyncMusicRequestGroup],
        awaitingMedia: [SoulSyncMediaRequest],
        wishlist: [SoulSyncWishlistTrack],
        imports: [SoulSyncImportInboxItem]
    ) -> [SoulSyncReviewItem] {
        var items: [SoulSyncReviewItem] = []
        items.append(contentsOf: quarantine.map(quarantineItem))
        items.append(contentsOf: downloads.filter(\.needsReview).map(unverifiedItem))
        items.append(contentsOf: pendingMusic.map(pendingMusicItem))
        items.append(contentsOf: pendingVideos.map(pendingVideoItem))
        items.append(contentsOf: pendingMedia.map(pendingMediaItem))
        items.append(contentsOf: awaitingMusic.map(awaitingMusicItem))
        items.append(contentsOf: awaitingMedia.map(awaitingMediaItem))
        items.append(contentsOf: wishlist.filter(isFailedWishlist).map(wishlistItem))
        items.append(contentsOf: imports.filter(\.needsReview).map(importItem))
        return items
    }

    static func isFailedWishlist(_ track: SoulSyncWishlistTrack) -> Bool {
        let reason = track.failureReason?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !reason.isEmpty else { return false }
        if (track.retryCount ?? 0) > 0 { return true }
        if let last = track.lastAttempted, !last.isEmpty { return true }
        let placeholders = ["Requested from SoulStream", "Added via API"]
        return !placeholders.contains(reason)
    }

    private static func quarantineItem(_ entry: SoulSyncQuarantineEntry) -> SoulSyncReviewItem {
        SoulSyncReviewItem(
            id: "quarantine:\(entry.id)",
            kind: .quarantine,
            title: entry.title,
            subtitle: entry.artistLine,
            reason: entry.reasonLine,
            approveTitle: "Use Anyway",
            denyTitle: "Deny",
            approveConfirmTitle: "Import this quarantined file?",
            denyConfirmTitle: "Delete this quarantined file?",
            approveConfirmMessage: "SoulSync will restore the file and import it, skipping the automatic checks that quarantined it. Other quarantined copies of the same song are removed.",
            denyConfirmMessage: "This deletes the quarantined file from disk. This cannot be undone.",
            quarantineID: entry.id,
            historyID: nil,
            requestProfileID: nil,
            requestKey: nil,
            requestID: nil,
            wishlistRemovalID: nil,
            importHistoryID: nil,
            importStatus: nil
        )
    }

    private static func unverifiedItem(_ download: SoulSyncUnifiedDownload) -> SoulSyncReviewItem {
        let historyID = download.historyId ?? 0
        return SoulSyncReviewItem(
            id: "unverified:\(historyID)",
            kind: .unverified,
            title: download.title ?? "Unknown track",
            subtitle: [download.artist, download.album].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "),
            reason: download.reasonLine,
            approveTitle: "Approve",
            denyTitle: "Deny",
            approveConfirmTitle: nil,
            denyConfirmTitle: "Delete this unverified file?",
            approveConfirmMessage: nil,
            denyConfirmMessage: "This deletes the file from disk, removes it from the library, and blacklists the source it came from. This cannot be undone.",
            quarantineID: nil,
            historyID: historyID,
            requestProfileID: nil,
            requestKey: nil,
            requestID: nil,
            wishlistRemovalID: nil,
            importHistoryID: nil,
            importStatus: nil
        )
    }

    private static func pendingMusicItem(_ group: SoulSyncMusicRequestGroup) -> SoulSyncReviewItem {
        let requester = group.requesterName.map { "Requested by \($0)" } ?? "Waiting for approval"
        return SoulSyncReviewItem(
            id: "music-request:\(group.id)",
            kind: .musicRequest,
            title: group.title,
            subtitle: [group.artist, requester].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "),
            reason: group.trackCount.map { "\($0) track\($0 == 1 ? "" : "s") waiting for approval." } ?? "Waiting for approval.",
            approveTitle: "Approve",
            denyTitle: "Deny",
            approveConfirmTitle: nil,
            denyConfirmTitle: "Decline this request?",
            approveConfirmMessage: nil,
            denyConfirmMessage: "The tracks come off the requester's wishlist and stay ignore-listed so a watchlist scan does not file them again.",
            quarantineID: nil,
            historyID: nil,
            requestProfileID: group.profileId,
            requestKey: group.key,
            requestID: nil,
            wishlistRemovalID: nil,
            importHistoryID: nil,
            importStatus: nil
        )
    }

    private static func pendingVideoItem(_ request: SoulSyncMusicVideoRequest) -> SoulSyncReviewItem {
        SoulSyncReviewItem(
            id: "music-video:\(request.id)",
            kind: .musicVideoRequest,
            title: request.title ?? "Music video",
            subtitle: [request.channel, request.requesterName.map { "Requested by \($0)" }].compactMap { $0 }.joined(separator: " · "),
            reason: "Music video request waiting for approval.",
            approveTitle: "Approve",
            denyTitle: "Deny",
            approveConfirmTitle: nil,
            denyConfirmTitle: "Decline this music video request?",
            approveConfirmMessage: nil,
            denyConfirmMessage: "The requester is told the video was declined.",
            quarantineID: nil,
            historyID: nil,
            requestProfileID: request.profileId,
            requestKey: nil,
            requestID: request.id,
            wishlistRemovalID: nil,
            importHistoryID: nil,
            importStatus: nil
        )
    }

    private static func pendingMediaItem(_ request: SoulSyncMediaRequest) -> SoulSyncReviewItem {
        let kind = request.kind == "audiobook" ? "Audiobook" : (request.kind?.capitalized ?? "Media")
        return SoulSyncReviewItem(
            id: "media-request:\(request.id)",
            kind: .mediaRequest,
            title: request.title ?? kind,
            subtitle: [request.artist, request.requesterName.map { "Requested by \($0)" }].compactMap { $0 }.joined(separator: " · "),
            reason: "\(kind) request waiting for approval.",
            approveTitle: "Approve",
            denyTitle: "Deny",
            approveConfirmTitle: nil,
            denyConfirmTitle: "Decline this request?",
            approveConfirmMessage: nil,
            denyConfirmMessage: "The requester is told the request was declined.",
            quarantineID: nil,
            historyID: nil,
            requestProfileID: request.profileId,
            requestKey: nil,
            requestID: request.id,
            wishlistRemovalID: nil,
            importHistoryID: nil,
            importStatus: nil
        )
    }

    private static func awaitingMusicItem(_ group: SoulSyncMusicRequestGroup) -> SoulSyncReviewItem {
        SoulSyncReviewItem(
            id: "awaiting-music:\(group.id)",
            kind: .awaitingMusic,
            title: group.title,
            subtitle: [group.artist, group.requesterName.map { "Requested by \($0)" }].compactMap { $0 }.joined(separator: " · "),
            reason: "Approved and waiting for a release pick. Approve downloads it automatically.",
            approveTitle: "Approve",
            denyTitle: nil,
            approveConfirmTitle: nil,
            denyConfirmTitle: nil,
            approveConfirmMessage: nil,
            denyConfirmMessage: nil,
            quarantineID: nil,
            historyID: nil,
            requestProfileID: group.profileId,
            requestKey: group.key,
            requestID: nil,
            wishlistRemovalID: nil,
            importHistoryID: nil,
            importStatus: nil
        )
    }

    private static func awaitingMediaItem(_ request: SoulSyncMediaRequest) -> SoulSyncReviewItem {
        SoulSyncReviewItem(
            id: "awaiting-media:\(request.id)",
            kind: .awaitingMedia,
            title: request.title ?? "Audiobook",
            subtitle: request.requesterName.map { "Requested by \($0)" } ?? "",
            reason: "Approved and waiting for a release pick. Approve downloads it automatically.",
            approveTitle: "Approve",
            denyTitle: nil,
            approveConfirmTitle: nil,
            denyConfirmTitle: nil,
            approveConfirmMessage: nil,
            denyConfirmMessage: nil,
            quarantineID: nil,
            historyID: nil,
            requestProfileID: request.profileId,
            requestKey: nil,
            requestID: request.id,
            wishlistRemovalID: nil,
            importHistoryID: nil,
            importStatus: nil
        )
    }

    private static func wishlistItem(_ track: SoulSyncWishlistTrack) -> SoulSyncReviewItem {
        SoulSyncReviewItem(
            id: "wishlist:\(track.id)",
            kind: .wishlistFailure,
            title: track.trackName,
            subtitle: [track.artistName, track.albumName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "),
            reason: track.failureReason ?? "Wishlist download failed.",
            approveTitle: "Retry",
            denyTitle: "Deny",
            approveConfirmTitle: nil,
            denyConfirmTitle: "Remove this wishlist track?",
            approveConfirmMessage: nil,
            denyConfirmMessage: "This removes the track from the SoulSync wishlist.",
            quarantineID: nil,
            historyID: nil,
            requestProfileID: track.profileId,
            requestKey: nil,
            requestID: track.id,
            wishlistRemovalID: track.removalID,
            importHistoryID: nil,
            importStatus: nil
        )
    }

    private static func importItem(_ item: SoulSyncImportInboxItem) -> SoulSyncReviewItem {
        let canApprove = item.status == "needs_review"
        let canRetry = item.status == "failed" || item.status == "partial" || item.status == "needs_identify"
        return SoulSyncReviewItem(
            id: "import:\(item.id)",
            kind: .importInbox,
            title: item.name ?? "Import",
            subtitle: item.artist ?? "",
            reason: item.reasonLine,
            approveTitle: canApprove ? "Approve" : (canRetry ? "Retry" : nil),
            denyTitle: "Deny",
            approveConfirmTitle: nil,
            denyConfirmTitle: "Reject this import?",
            approveConfirmMessage: nil,
            denyConfirmMessage: "SoulSync marks the import rejected. Files stay in the import folder until you remove them there.",
            quarantineID: nil,
            historyID: nil,
            requestProfileID: nil,
            requestKey: nil,
            requestID: nil,
            wishlistRemovalID: nil,
            importHistoryID: item.historyId,
            importStatus: item.status
        )
    }
}
