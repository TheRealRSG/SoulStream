import SwiftUI

struct SoulSyncRequestsView: View {
    @Environment(\.appContainer) private var container

    @State private var model = SoulSyncRequestsViewModel()
    @State private var showSearch = false
    @State private var showSoulSyncSignIn = false
    @State private var selectedReviewItem: SoulSyncReviewItem?
    @State private var pendingConfirm: ReviewConfirm?

    private struct ReviewConfirm: Identifiable {
        let id = UUID()
        let item: SoulSyncReviewItem
        let approve: Bool
        let title: String
        let message: String
        let actionTitle: String
    }

    var body: some View {
        Group {
            if model.isLoading && model.wishlist.isEmpty && model.downloads.isEmpty && model.reviewItems.isEmpty {
                LoadingStateView()
            } else if let errorMessage = model.errorMessage, model.wishlist.isEmpty && model.downloads.isEmpty && model.reviewItems.isEmpty {
                EmptyStateView(
                    systemImage: "exclamationmark.triangle",
                    title: "Couldn't Load SoulSync",
                    subtitle: LocalizedStringKey(errorMessage),
                    action: .init(label: "Retry") { Task { await reload() } }
                )
            } else {
                List {
                    if let errorMessage = model.errorMessage {
                        SoulSyncDismissibleErrorBanner(text: errorMessage) {
                            model.dismissError()
                        }
                    }
                    if let needsReauth = container?.soulSyncSettings.needsReauth {
                        SoulSyncReauthBanner(reason: needsReauth.reason.shortMessage) {
                            showSoulSyncSignIn = true
                        }
                    } else if model.needsSoulSyncSignIn {
                        Button("Sign in to SoulSync") { showSoulSyncSignIn = true }
                            .accessibilityIdentifier("soulsync.requests.sign-in-banner")
                    }
                    needsReviewSection
                    wishlistSection
                    downloadsSection
                }
                .miniPlayerBottomMargin()
            }
        }
        .navigationTitle("SoulSync")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Process Wishlist", systemImage: "arrow.triangle.2.circlepath") {
                    Task { await model.processWishlist(settings: container?.soulSyncSettings) }
                }
                .disabled(model.isProcessing || model.wishlist.isEmpty)
                Button("Search", systemImage: "magnifyingglass") { showSearch = true }
            }
        }
        .sheet(isPresented: $showSearch, onDismiss: { Task { await reload() } }) {
            SoulSyncSearchView()
        }
        .sheet(isPresented: $showSoulSyncSignIn, onDismiss: { Task { await reload() } }) {
            NavigationStack {
                SoulSyncSettingsView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { showSoulSyncSignIn = false }
                        }
                    }
            }
        }
        .sheet(item: $selectedReviewItem) { item in
            SoulSyncReviewDetailSheet(
                item: item,
                canAct: model.canAct(on: item),
                accessMessage: model.reviewAccessMessage,
                onApprove: { requestApprove(item) },
                onDeny: { requestDeny(item) }
            )
        }
        .confirmationDialog(
            pendingConfirm?.title ?? "",
            isPresented: Binding(
                get: { pendingConfirm != nil },
                set: { if !$0 { pendingConfirm = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let pendingConfirm {
                Button(pendingConfirm.actionTitle, role: pendingConfirm.approve ? nil : .destructive) {
                    let confirm = pendingConfirm
                    self.pendingConfirm = nil
                    Task {
                        if confirm.approve {
                            await model.approve(confirm.item, settings: container?.soulSyncSettings)
                        } else {
                            await model.deny(confirm.item, settings: container?.soulSyncSettings)
                        }
                    }
                }
            }
            Button("Cancel", role: .cancel) { pendingConfirm = nil }
        } message: {
            Text(pendingConfirm?.message ?? "")
        }
        .task(id: container?.soulSyncSettings.connectionRevision) { await reload() }
        .refreshable { await reload() }
        .onAppear {
            Task { await container?.soulSyncSettings.evaluateSessionHealth(trigger: .requestsTab) }
        }
    }

    private var needsReviewSection: some View {
        Section {
            if case .denied = model.reviewAccess, let reviewAccessMessage = model.reviewAccessMessage {
                Text(reviewAccessMessage)
                    .font(.soulStreamCaption)
                    .foregroundStyle(.secondary)
            }
            if model.needsSoulSyncSignIn {
                Text(SoulSyncRequestsViewModel.signInToApproveMessage)
                    .font(.soulStreamCaption)
                    .foregroundStyle(.secondary)
                Button("Sign in to SoulSync") { showSoulSyncSignIn = true }
                    .accessibilityIdentifier("soulsync.requests.sign-in")
            }
            if model.reviewItems.isEmpty {
                Text("Nothing needs review")
                    .foregroundStyle(.secondary)
            } else {
                if case .allowed = model.reviewAccess, let reviewAccessMessage = model.reviewAccessMessage {
                    Text(reviewAccessMessage)
                        .font(.soulStreamCaption)
                        .foregroundStyle(.secondary)
                }
                ForEach(model.reviewItems) { item in
                    SoulSyncReviewRow(item: item)
                        .contentShape(Rectangle())
                        .onTapGesture { selectedReviewItem = item }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if model.canAct(on: item) {
                                if item.canDeny {
                                    Button(item.denyTitle ?? "Deny", role: .destructive) {
                                        requestDeny(item)
                                    }
                                }
                                if item.canApprove {
                                    Button(item.approveTitle ?? "Approve") {
                                        requestApprove(item)
                                    }
                                    .tint(.green)
                                }
                            }
                        }
                        .contextMenu {
                            if model.canAct(on: item) {
                                if item.canApprove {
                                    Button(item.approveTitle ?? "Approve") { requestApprove(item) }
                                }
                                if item.canDeny {
                                    Button(item.denyTitle ?? "Deny", role: .destructive) { requestDeny(item) }
                                }
                            }
                            Button("Details") { selectedReviewItem = item }
                        }
                }
            }
        } header: {
            HStack {
                Text("Needs Review")
                Spacer()
                if model.reviewCount > 0 {
                    Text("\(model.reviewCount)")
                        .font(.soulStreamCaption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(.orange.opacity(0.2), in: Capsule())
                        .accessibilityLabel("\(model.reviewCount) items need review")
                }
            }
        }
    }

    private var wishlistSection: some View {
        Section("Wishlist") {
            if model.wishlist.isEmpty {
                Text("No requested tracks yet. Search SoulSync to add music.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.wishlist) { track in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(track.trackName).font(.soulStreamCellTitle)
                        Text(track.artistName).font(.soulStreamCaption).foregroundStyle(.secondary)
                        if let album = track.albumName, !album.isEmpty {
                            Text(album).font(.soulStreamCaption2).foregroundStyle(.secondary)
                        }
                        if let reason = track.failureReason, !reason.isEmpty {
                            SoulSyncExpandableMessage(text: reason)
                        }
                    }
                    .swipeActions {
                        Button("Remove", role: .destructive) {
                            Task { await model.removeWishlistTrack(track) }
                        }
                    }
                }
            }
        }
    }

    private var downloadsSection: some View {
        Section("Downloads") {
            if model.downloads.isEmpty {
                Text("No active downloads.").foregroundStyle(.secondary)
            } else {
                ForEach(model.downloads) { task in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(task.trackName ?? task.filename ?? task.id).font(.soulStreamCellTitle)
                        Text([task.artistName, task.status, task.progress.map { "\($0)%" }]
                            .compactMap { $0 }
                            .joined(separator: " · "))
                            .font(.soulStreamCaption)
                            .foregroundStyle(.secondary)
                        if let error = task.error, !error.isEmpty {
                            SoulSyncExpandableMessage(text: error)
                        }
                    }
                    .swipeActions {
                        if task.status != "completed" {
                            Button("Cancel", role: .destructive) {
                                Task { await model.cancelDownload(task) }
                            }
                        }
                    }
                }
            }
        }
    }

    private func reload() async {
        await container?.soulSyncSettings.evaluateSessionHealth(trigger: .requestsTab)
        await model.load(using: container?.soulSyncSettings)
    }

    private func requestApprove(_ item: SoulSyncReviewItem) {
        selectedReviewItem = nil
        if let title = item.approveConfirmTitle, let message = item.approveConfirmMessage {
            pendingConfirm = ReviewConfirm(
                item: item,
                approve: true,
                title: title,
                message: message,
                actionTitle: item.approveTitle ?? "Approve"
            )
        } else {
            Task { await model.approve(item, settings: container?.soulSyncSettings) }
        }
    }

    private func requestDeny(_ item: SoulSyncReviewItem) {
        selectedReviewItem = nil
        if let title = item.denyConfirmTitle, let message = item.denyConfirmMessage {
            pendingConfirm = ReviewConfirm(
                item: item,
                approve: false,
                title: title,
                message: message,
                actionTitle: item.denyTitle ?? "Deny"
            )
        } else {
            Task { await model.deny(item, settings: container?.soulSyncSettings) }
        }
    }
}

private struct SoulSyncReviewRow: View {
    let item: SoulSyncReviewItem

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.title).font(.soulStreamCellTitle)
            if !item.subtitle.isEmpty {
                Text(item.subtitle).font(.soulStreamCaption).foregroundStyle(.secondary)
            }
            SoulSyncExpandableMessage(text: item.reason)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

private struct SoulSyncReviewDetailSheet: View {
    let item: SoulSyncReviewItem
    let canAct: Bool
    let accessMessage: String?
    let onApprove: () -> Void
    let onDeny: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(item.title).font(.soulStreamCellTitle)
                    if !item.subtitle.isEmpty {
                        Text(item.subtitle).foregroundStyle(.secondary)
                    }
                    Text(item.reason)
                        .font(.soulStreamCaption)
                        .foregroundStyle(.orange)
                        .textSelection(.enabled)
                }
                if !canAct, let accessMessage {
                    Section {
                        Text(accessMessage).foregroundStyle(.secondary)
                    }
                }
                if canAct {
                    Section {
                        if item.canApprove {
                            Button(item.approveTitle ?? "Approve", action: onApprove)
                                .tint(.green)
                        }
                        if item.canDeny {
                            Button(item.denyTitle ?? "Deny", role: .destructive, action: onDeny)
                        }
                    }
                }
            }
            .navigationTitle("Needs Review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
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
struct SoulSyncExpandableMessage: View {
    let text: String
    @State private var showFullText = false

    private var canExpand: Bool {
        text.count > SoulSyncFailureReasonPreview.characterLimit
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(SoulSyncFailureReasonPreview.text(text, expanded: false))
                .font(.soulStreamCaption2)
                .foregroundStyle(.orange)
            if canExpand {
                Button("Show more") {
                    showFullText = true
                }
                .font(.soulStreamCaption2)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $showFullText) {
            FullMessageSheet(title: "Failure Reason", text: text)
        }
    }
}

struct SoulSyncReauthBanner: View {
    let reason: String
    var onSignIn: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("SoulSync sign-in needed")
                .font(.soulStreamCellTitle)
            Text(reason)
                .font(.soulStreamCaption)
                .foregroundStyle(.secondary)
            Button("Sign in again", action: onSignIn)
                .accessibilityIdentifier("soulsync.reauth.sign-in")
        }
        .accessibilityIdentifier("soulsync.reauth.banner")
    }
}

/// Requests errors stay on screen until the listener dismisses them.
struct SoulSyncDismissibleErrorBanner: View {
    let text: String
    var onDismiss: () -> Void
    @State private var showFullText = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button {
                showFullText = true
            } label: {
                Text(SoulSyncFailureReasonPreview.text(text, expanded: false))
                    .font(.soulStreamCaption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.soulStreamCaption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .sheet(isPresented: $showFullText) {
            FullMessageSheet(title: "Error", text: text)
        }
        .accessibilityIdentifier("soulsync.requests.error")
    }
}
