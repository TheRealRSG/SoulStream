import SwiftUI

struct ToastView: View {
    let toast: ToastService.Toast
    var onDismiss: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: SoulStreamSpacing.s) {
            leading

            VStack(alignment: .leading, spacing: 1) {
                Text(LocalizedStringKey(toast.message))
                    .font(.soulStreamCellTitle)
                    .lineLimit(toast.style == .error ? 3 : 4)
                if let subtitle = toast.subtitle {
                    Text(subtitle)
                        .font(.soulStreamCaption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .multilineTextAlignment(.leading)

            if case .undoQueueRemoval = toast.action {
                Text("Undo").font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.soulStreamAccent)
                    .padding(.leading, SoulStreamSpacing.s)
            } else if toast.action != nil {
                Image(systemName: "chevron.forward")
                    .font(.soulStreamCaption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, SoulStreamSpacing.s)
            }

            if toast.style == .error, let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.soulStreamCaption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
                .accessibilityIdentifier("toast.dismiss")
            }
        }
        .padding(.horizontal, SoulStreamSpacing.m)
        .padding(.vertical, SoulStreamSpacing.s)
        .background(
            RoundedRectangle(cornerRadius: SoulStreamCornerRadius.large)
                .fill(.regularMaterial)
        )
        .padding(.horizontal, SoulStreamSpacing.l)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    @ViewBuilder
    private var leading: some View {
        if let coverArtId = toast.coverArtId {
            CoverArtView(id: coverArtId, size: 120)
                .frame(width: 34, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: SoulStreamCornerRadius.standard))
        } else {
            Image(systemName: toast.style.systemImage)
                .foregroundStyle(toast.style.tint)
        }
    }
}

struct FullMessageSheet: View {
    let title: String
    let text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text)
                    .font(.soulStreamCaption)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .textSelection(.enabled)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(.background)
    }
}

struct ToastOverlay: ViewModifier {
    var reservesMiniPlayerSpace = true
    @Environment(ToastService.self) private var toastService
    @Environment(\.appContainer) private var container
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fullErrorText: String?
    @State private var dragOffset: CGFloat = 0

    private var miniPlayerVisible: Bool {
        container?.playerState.currentTrack != nil || container?.playerState.isLiveStream == true
    }

    private var bottomInset: CGFloat {
        reservesMiniPlayerSpace && miniPlayerVisible ? SoulStreamSpacing.miniPlayerBottomMargin + SoulStreamSpacing.s : SoulStreamSpacing.l
    }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let toast = toastService.current {
                    toastContent(toast)
                        .padding(.bottom, bottomInset)
                        .offset(y: dragOffset)
                        .id(toast.id)
                }
            }
            .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.8), value: toastService.current)
            .sheet(isPresented: Binding(
                get: { fullErrorText != nil },
                set: { if !$0 { fullErrorText = nil } }
            )) {
                FullMessageSheet(title: "Error", text: fullErrorText ?? "")
            }
    }

    @ViewBuilder
    private func toastContent(_ toast: ToastService.Toast) -> some View {
        if toast.action != nil {
            Button { handleTap(toast) } label: {
                ToastView(toast: toast).frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(undoIdentifier(toast))
        } else if toast.style == .error {
            ToastView(toast: toast, onDismiss: { toastService.dismiss() })
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .onTapGesture {
                    fullErrorText = toast.message
                }
                .gesture(errorDismissGesture)
                .accessibilityIdentifier("toast.error")
                .accessibilityHint("Shows the full error. Swipe or use the close button to dismiss.")
        } else {
            ToastView(toast: toast).allowsHitTesting(false)
        }
    }

    private var errorDismissGesture: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                toastService.pauseAutoDismiss()
                dragOffset = max(0, value.translation.height)
            }
            .onEnded { value in
                if value.translation.height > 40 {
                    toastService.dismiss()
                } else {
                    toastService.resumeAutoDismiss()
                }
                dragOffset = 0
            }
    }

    private func undoIdentifier(_ toast: ToastService.Toast) -> String {
        if case .undoQueueRemoval = toast.action { return "toast.undoQueue" }
        return "toast.action"
    }

    private func handleTap(_ toast: ToastService.Toast) {
        guard let action = toast.action else { return }
        toastService.dismiss()
        switch action {
        case .undoQueueRemoval(let removal):
            Task {
                if await container?.playerService.restoreQueueTrack(removal) == true {
                    toastService.showConfirmation(String(localized: "Restored to queue"), coverArtId: removal.song.coverArtId)
                } else {
                    toastService.show(String(localized: "The queue has changed. This removal can no longer be undone."))
                }
            }
        case .navigateToDownloads:
            NotificationCenter.default.post(name: .soulStreamNavigateToDownloads, object: nil)
        case let .navigateToPlaylist(id, name, coverArtId):
            postNavigateToPlaylist(playlistId: id, name: name, coverArtId: coverArtId)
        }
    }
}

extension View {
    func toastOverlay(reservesMiniPlayerSpace: Bool = true) -> some View {
        modifier(ToastOverlay(reservesMiniPlayerSpace: reservesMiniPlayerSpace))
    }
}
