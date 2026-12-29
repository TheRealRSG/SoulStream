import SwiftUI

struct SoulSyncRequestsView: View {
    @Environment(\.appContainer) private var container

    @State private var client: SoulSyncClient?
    @State private var wishlist: [SoulSyncWishlistTrack] = []
    @State private var downloads: [SoulSyncDownloadTask] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showSearch = false
    @State private var isProcessing = false

    var body: some View {
        Group {
            if isLoading && wishlist.isEmpty && downloads.isEmpty {
                LoadingStateView()
            } else if let errorMessage, wishlist.isEmpty && downloads.isEmpty {
                EmptyStateView(
                    systemImage: "exclamationmark.triangle",
                    title: "Couldn't Load SoulSync",
                    subtitle: LocalizedStringKey(errorMessage),
                    action: .init(label: "Retry") { Task { await load() } }
                )
            } else {
                List {
                    if let errorMessage {
                        Text(errorMessage).foregroundStyle(.secondary)
                    }
                    Section("Wishlist") {
                        if wishlist.isEmpty {
                            Text("No requested tracks yet. Search SoulSync to add music.")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(wishlist) { track in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(track.trackName).font(.minidiscCellTitle)
                                    Text(track.artistName).font(.minidiscCaption).foregroundStyle(.secondary)
                                    if let album = track.albumName, !album.isEmpty {
                                        Text(album).font(.minidiscCaption2).foregroundStyle(.secondary)
                                    }
                                    if let reason = track.failureReason, !reason.isEmpty {
                                        SoulSyncExpandableMessage(text: reason)
                                    }
                                }
                                .swipeActions {
                                    Button("Remove", role: .destructive) {
                                        Task { await remove(track) }
                                    }
                                }
                            }
                        }
                    }
                    Section("Downloads") {
                        if downloads.isEmpty {
                            Text("No active downloads.").foregroundStyle(.secondary)
                        } else {
                            ForEach(downloads) { task in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(task.trackName ?? task.filename ?? task.id).font(.minidiscCellTitle)
                                    Text([task.artistName, task.status, task.progress.map { "\($0)%" }]
                                        .compactMap { $0 }
                                        .joined(separator: " · "))
                                        .font(.minidiscCaption)
                                        .foregroundStyle(.secondary)
                                    if let error = task.error, !error.isEmpty {
                                        SoulSyncExpandableMessage(text: error)
                                    }
                                }
                                .swipeActions {
                                    if task.status != "completed" {
                                        Button("Cancel", role: .destructive) {
                                            Task { await cancel(task) }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .miniPlayerBottomMargin()
            }
        }
        .navigationTitle("SoulSync")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Process Wishlist", systemImage: "arrow.triangle.2.circlepath") {
                    Task { await processWishlist() }
                }
                .disabled(isProcessing || wishlist.isEmpty)
                Button("Search", systemImage: "magnifyingglass") { showSearch = true }
            }
        }
        .sheet(isPresented: $showSearch, onDismiss: { Task { await load() } }) {
            SoulSyncSearchView()
        }
        .task(id: container?.soulSyncSettings.connectionRevision) { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        client = await container?.soulSyncSettings.makeClient()
        guard let client else {
            errorMessage = String(localized: "Connect SoulSync in Settings.")
            return
        }
        do {
            let (page, _) = try await client.wishlist()
            wishlist = page.tracks
            downloads = (try? await client.downloads()) ?? []
            errorMessage = nil
        } catch {
            errorMessage = message(for: error)
        }
    }

    private func remove(_ track: SoulSyncWishlistTrack) async {
        guard let client else { return }
        do {
            try await client.removeFromWishlist(id: track.removalID)
            wishlist.removeAll { $0.id == track.id }
        } catch {
            errorMessage = message(for: error)
        }
    }

    private func cancel(_ task: SoulSyncDownloadTask) async {
        guard let client else { return }
        do {
            try await client.cancelDownload(id: task.id, username: task.username)
            await load()
        } catch {
            errorMessage = message(for: error)
        }
    }

    private func processWishlist() async {
        guard let client else { return }
        isProcessing = true
        defer { isProcessing = false }
        do {
            try await client.processWishlist()
            await load()
        } catch {
            errorMessage = message(for: error)
        }
    }

    private func message(for error: Error) -> String {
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

/// Preview length for SoulSync failure and download-error text in list rows.
enum SoulSyncFailureReasonPreview {
    static let characterLimit = 128

    static func text(_ value: String, expanded: Bool) -> String {
        guard !expanded, value.count > characterLimit else { return value }
        return String(value.prefix(characterLimit)) + "…"
    }
}

/// Shows at most `SoulSyncFailureReasonPreview.characterLimit` characters in the row.
/// Tapping Show more presents the full text without stretching the list row.
private struct SoulSyncExpandableMessage: View {
    let text: String
    @State private var showFullText = false

    private var canExpand: Bool {
        text.count > SoulSyncFailureReasonPreview.characterLimit
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(SoulSyncFailureReasonPreview.text(text, expanded: false))
                .font(.minidiscCaption2)
                .foregroundStyle(.orange)
            if canExpand {
                Button("Show more") {
                    showFullText = true
                }
                .font(.minidiscCaption2)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $showFullText) {
            NavigationStack {
                ScrollView {
                    Text(text)
                        .font(.minidiscCaption)
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .textSelection(.enabled)
                }
                .navigationTitle("Failure Reason")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showFullText = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .presentationBackground(.background)
        }
    }
}
