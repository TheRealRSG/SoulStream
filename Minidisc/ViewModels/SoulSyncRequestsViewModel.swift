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
    var needsSoulSyncSignIn = false
    var isSignedIn = false

    private var client: SoulSyncClient?
    private var actionInFlight: Set<String> = []
    private var stickyError = false

    func dismissError() {
        stickyError = false
        errorMessage = nil
    }

    var reviewCount: Int { reviewItems.count }

    var webReviewAvailable: Bool { true }

    func canAct(on item: SoulSyncReviewItem) -> Bool {
        true
    }

    func load(using settings: SoulSyncSettings?) async {
        isLoading = true
        defer { isLoading = false }
        isSignedIn = settings?.isSignedIn == true
        if isSignedIn {
            needsSoulSyncSignIn = false
            if case .denied = reviewAccess {
                reviewAccess = .unknown
                reviewAccessMessage = nil
            }
        }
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
            if !stickyError {
                errorMessage = nil
            }
        } catch {
            stickyError = false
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
            stickyError = true
            errorMessage = Self.message(for: error)
        }
    }

    func cancelDownload(_ task: SoulSyncDownloadTask) async {
        guard let client else { return }
        do {
            try await client.cancelDownload(id: task.id, username: task.username)
            downloads.removeAll { $0.id == task.id }
        } catch {
            stickyError = true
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
            stickyError = true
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
        isSignedIn = settings?.isSignedIn == true
        client = await settings?.makeClient() ?? client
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
            stickyError = false
            errorMessage = nil
            needsSoulSyncSignIn = false
        } catch {
            reviewItems = previousReview
            wishlist = previousWishlist
            let message = Self.actionMessage(for: error, signedIn: settings?.isSignedIn == true)
            stickyError = true
            errorMessage = message
            needsSoulSyncSignIn = Self.needsSignIn(for: error, signedIn: settings?.isSignedIn == true)
            if needsSoulSyncSignIn {
                reviewAccess = .denied(Self.signInToApproveMessage)
                reviewAccessMessage = Self.signInToApproveMessage
            }
            await load(using: settings)
            stickyError = true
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

    static let signInToApproveMessage = String(localized: "Sign in to SoulSync to approve this")

    static let adminRefusalExplanation = String(localized: "This API key cannot approve or deny review items. Sign in to SoulSync in Settings, or use an admin key from SoulSync Settings › API.")

    static func isAdminRefusal(_ error: Error) -> Bool {
        if let error = error as? SoulSyncError {
            switch error {
            case .api(_, let message):
                let lowered = message.lowercased()
                return lowered.contains("admin") || lowered.contains("read-only") || lowered.contains("scope")
            default:
                return false
            }
        }
        return false
    }

    static func needsSignIn(for error: Error, signedIn: Bool) -> Bool {
        if signedIn { return false }
        if let error = error as? SoulSyncError {
            switch error {
            case .api(let code, let message):
                if code == "LOGIN_REQUIRED" { return true }
                let lowered = message.lowercased()
                return lowered.contains("sign in to soulsync") || isAdminRefusal(error)
            case .unauthorized:
                return true
            default:
                return false
            }
        }
        return false
    }

    static func actionMessage(for error: Error, signedIn: Bool) -> String {
        if needsSignIn(for: error, signedIn: signedIn) {
            return signInToApproveMessage
        }
        return message(for: error)
    }

    static func message(for error: Error) -> String {
        SoulSyncError.userMessage(for: error)
    }
}
