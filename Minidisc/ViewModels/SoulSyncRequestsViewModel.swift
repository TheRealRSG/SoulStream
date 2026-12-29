import Foundation
import Observation

@Observable
@MainActor
final class SoulSyncRequestsViewModel {
    var wishlist: [SoulSyncWishlistTrack] = []
    var downloads: [SoulSyncDownloadTask] = []
    var reviewItems: [SoulSyncReviewItem] = []
    var isLoading = true
    var isProcessing = false
    var errorMessage: String?
    var reviewAccess: SoulSyncReviewAccess = .unknown
    var reviewAccessMessage: String?

    private var client: SoulSyncClient?
    private var actionInFlight: Set<String> = []

    var reviewCount: Int { reviewItems.count }

    var webReviewAvailable: Bool {
        if case .denied = reviewAccess { return false }
        return true
    }

    func canAct(on item: SoulSyncReviewItem) -> Bool {
        if item.kind == .wishlistFailure { return true }
        return webReviewAvailable
    }

    func load(using settings: SoulSyncSettings?) async {
        isLoading = true
        defer { isLoading = false }
        client = await settings?.makeClient()
        guard let client else {
            errorMessage = String(localized: "Connect SoulSync in Settings.")
            wishlist = []
            downloads = []
            reviewItems = []
            return
        }
        do {
            let (page, _) = try await client.wishlist(limit: 200)
            wishlist = page.tracks
            downloads = (try? await client.downloads()) ?? []
            await loadReview(using: client, wishlist: page.tracks)
            errorMessage = nil
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    func removeWishlistTrack(_ track: SoulSyncWishlistTrack) async {
        guard let client else { return }
        do {
            try await client.removeFromWishlist(id: track.removalID)
            wishlist.removeAll { $0.id == track.id }
            reviewItems.removeAll { $0.wishlistRemovalID == track.removalID && $0.kind == .wishlistFailure }
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    func cancelDownload(_ task: SoulSyncDownloadTask) async {
        guard let client else { return }
        do {
            try await client.cancelDownload(id: task.id, username: task.username)
            downloads.removeAll { $0.id == task.id }
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    func processWishlist(settings: SoulSyncSettings?) async {
        guard let client else { return }
        isProcessing = true
        defer { isProcessing = false }
        do {
            try await client.processWishlist()
            await load(using: settings)
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    func approve(_ item: SoulSyncReviewItem, settings: SoulSyncSettings?) async {
        await perform(item, settings: settings) { client in
            try await client.approveReviewItem(item)
        }
    }

    func deny(_ item: SoulSyncReviewItem, settings: SoulSyncSettings?) async {
        await perform(item, settings: settings) { client in
            try await client.denyReviewItem(item)
        }
    }

    private func perform(
        _ item: SoulSyncReviewItem,
        settings: SoulSyncSettings?,
        action: (SoulSyncClient) async throws -> Void
    ) async {
        guard canAct(on: item) else {
            errorMessage = reviewAccessMessage
            return
        }
        guard let client else { return }
        guard !actionInFlight.contains(item.id) else { return }
        actionInFlight.insert(item.id)
        defer { actionInFlight.remove(item.id) }

        let previousReview = reviewItems
        let previousWishlist = wishlist
        reviewItems.removeAll { $0.id == item.id }
        if item.kind == .wishlistFailure, let removalID = item.wishlistRemovalID {
            wishlist.removeAll { $0.removalID == removalID }
        }

        do {
            try await action(client)
            errorMessage = nil
        } catch {
            reviewItems = previousReview
            wishlist = previousWishlist
            let message = Self.message(for: error)
            errorMessage = message
            if Self.isAdminRefusal(error) {
                reviewAccess = .denied(Self.adminRefusalExplanation)
                reviewAccessMessage = Self.adminRefusalExplanation
            }
            await load(using: settings)
            errorMessage = message
        }
    }

    private func loadReview(using client: SoulSyncClient, wishlist: [SoulSyncWishlistTrack]) async {
        var quarantine: [SoulSyncQuarantineEntry] = []
        var unified: [SoulSyncUnifiedDownload] = []
        var pendingMusic: [SoulSyncMusicRequestGroup] = []
        var pendingVideos: [SoulSyncMusicVideoRequest] = []
        var pendingMedia: [SoulSyncMediaRequest] = []
        var awaitingMusic: [SoulSyncMusicRequestGroup] = []
        var awaitingMedia: [SoulSyncMediaRequest] = []
        var imports: [SoulSyncImportInboxItem] = []
        var webFailures = 0
        var webAttempts = 0
        var lastWebError: String?

        func capture(_ error: Error) {
            webFailures += 1
            lastWebError = Self.message(for: error)
        }

        webAttempts += 1
        do { quarantine = try await client.quarantineEntries() } catch { capture(error) }

        webAttempts += 1
        do { unified = try await client.unifiedDownloads() } catch { capture(error) }

        webAttempts += 1
        do {
            let pending = try await client.pendingMusicRequests()
            pendingMusic = pending.pending
            pendingVideos = pending.pendingVideos
            pendingMedia = pending.pendingMedia
        } catch { capture(error) }

        webAttempts += 1
        do {
            let awaiting = try await client.awaitingRequests()
            awaitingMusic = awaiting.music
            awaitingMedia = awaiting.media
        } catch { capture(error) }

        webAttempts += 1
        do {
            let inbox = try await client.importInbox()
            if inbox.scanning != true {
                imports = inbox.items
            }
        } catch { capture(error) }

        reviewItems = SoulSyncReviewCatalog.items(
            quarantine: quarantine,
            downloads: unified,
            pendingMusic: pendingMusic,
            pendingVideos: pendingVideos,
            pendingMedia: pendingMedia,
            awaitingMusic: awaitingMusic,
            awaitingMedia: awaitingMedia,
            wishlist: wishlist,
            imports: imports
        )

        if webFailures == webAttempts {
            let explanation = lastWebError ?? Self.adminRefusalExplanation
            reviewAccess = .denied(explanation)
            reviewAccessMessage = String(localized: "Needs Review needs an admin SoulSync API key. \(explanation)")
        } else if webFailures > 0 {
            reviewAccess = .allowed
            reviewAccessMessage = lastWebError
        } else {
            reviewAccess = .allowed
            reviewAccessMessage = nil
        }
    }

    static let adminRefusalExplanation = String(localized: "This API key cannot approve or deny review items. Use an admin key from SoulSync Settings › API. If Require login or a launch PIN is on, quarantine and unverified-file actions also need that admin session rule on the server.")

    static func isAdminRefusal(_ error: Error) -> Bool {
        if let error = error as? SoulSyncError {
            switch error {
            case .unauthorized:
                return true
            case .api(_, let message):
                let lowered = message.lowercased()
                return lowered.contains("admin") || lowered.contains("read-only") || lowered.contains("scope")
            default:
                return false
            }
        }
        return false
    }

    static func message(for error: Error) -> String {
        if let error = error as? SoulSyncError {
            switch error {
            case .unauthorized: return String(localized: "The API key was rejected.")
            case .offline: return UserFacingError.noNetwork.displayMessage
            case .api(_, let message), .transport(let message), .decoding(let message): return message
            case .htmlResponse: return String(localized: "The server returned a web page, not SoulSync data.")
            case .cancelled: return String(localized: "The request was cancelled.")
            case .badURL: return String(localized: "That does not look like a valid address.")
            }
        }
        return error.localizedDescription
    }
}
