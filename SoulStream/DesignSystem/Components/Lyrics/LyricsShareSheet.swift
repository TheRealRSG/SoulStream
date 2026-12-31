import SwiftUI
import UIKit

struct LyricsSharePresentation: Identifiable {
    let id = UUID()
    let track: DisplayableSong
    let lines: [LyricsDisplayLine]
    let initialIndex: Int?
    let colors: [Color]
    let serverID: UUID?
}

struct LyricsShareSheet: View {
    let presentation: LyricsSharePresentation

    @Environment(\.dismiss) private var dismiss
    @Environment(\.appContainer) private var container
    @Environment(ArtworkImageCache.self) private var artworkCache
    @State private var selection: LyricsShareSelection
    @State private var artwork: PlatformImage?
    @State private var shareContent: ShareContent?
    @State private var showLimitMessage = false
    @State private var includeLink = true
    @State private var shareRequest: ShareRequest?

    private struct ShareRequest: Identifiable {
        let id = UUID()
        let image: UIImage?
        let text: String
        let includeLink: Bool
    }

    private struct ShareContent: Identifiable {
        let id = UUID()
        let image: UIImage?
        let text: String
        let url: URL?
    }

    init(presentation: LyricsSharePresentation) {
        self.presentation = presentation
        _selection = State(initialValue: LyricsShareSelection(
            displayLines: presentation.lines, initialIndex: presentation.initialIndex
        ))
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: SoulStreamSpacing.m) {
                        Text("Select the lyrics you want to share")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        if presentation.track.usesSubsonicID, container?.serverState.isOnline == true,
                           presentation.serverID == container?.serverState.activeServer?.id {
                            Toggle("Include public song link when available", isOn: $includeLink)
                                .font(.subheadline)
                                .accessibilityIdentifier("lyrics.share.includeLink")
                        }

                        ForEach(selection.lines) { line in
                            lineButton(line)
                                .id(line.id)
                        }
                    }
                    .padding(SoulStreamSpacing.l)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !selection.selectedText.isEmpty {
                        ScrollView {
                            LyricsShareCard(
                                text: selection.selectedText,
                                track: presentation.track,
                                artwork: artwork,
                                colors: presentation.colors
                            )
                            .accessibilityIdentifier("lyrics.share.preview")
                        }
                        .frame(maxHeight: 150)
                        .padding(.horizontal, SoulStreamSpacing.l)
                        .padding(.vertical, SoulStreamSpacing.s)
                        .background(.background)
                    }
                }
                .task {
                    if let id = presentation.initialIndex, selection.lines.contains(where: { $0.id == id }) {
                        proxy.scrollTo(id, anchor: .center)
                    }
                    let id = presentation.track.coverArtId ?? presentation.track.id
                    artwork = artworkCache.cachedImage(for: id, tier: .hero)
                        ?? artworkCache.cachedImage(for: id, tier: .thumb)
                    if artwork == nil {
                        artwork = container?.serverState.isOnline == false
                            ? await artworkCache.loadCached(coverArtId: id, tier: .thumb)
                            : await artworkCache.load(coverArtId: id, tier: .thumb)
                    }
                }
            }
            .navigationTitle("Share Lyrics")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Share") { renderAndShare() }
                        .disabled(selection.selectedText.isEmpty || shareRequest != nil)
                        .accessibilityIdentifier("lyrics.share.confirm")
                }
            }
            .alert("Selection too long", isPresented: $showLimitMessage) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Choose fewer lyrics to share.")
            }
        }
        .sheet(item: $shareContent) { share in
            if let image = share.image {
                SystemShareSheet(item: image, additionalItems: share.url.map { [$0] } ?? [])
            } else {
                SystemShareSheet(item: share.text, additionalItems: share.url.map { [$0] } ?? [])
            }
        }
        .task(id: shareRequest?.id) { await prepareShare() }
        .presentationDragIndicator(.visible)
    }

    private func lineButton(_ line: LyricsShareSelection.Line) -> some View {
        let isSelected = selection.selectedIDs.contains(line.id)
        return Button {
            if selection.toggle(line.id) {
                HapticFeedback.light.trigger()
            } else {
                showLimitMessage = true
            }
        } label: {
            HStack(alignment: .top, spacing: SoulStreamSpacing.m) {
                Text(line.text)
                    .font(.headline)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.soulStreamAccent : Color.secondary)
            }
            .padding(SoulStreamSpacing.m)
            .background(isSelected ? Color.soulStreamAccent.opacity(0.18) : Color.secondary.opacity(0.1),
                        in: RoundedRectangle(cornerRadius: SoulStreamCornerRadius.standard))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("lyrics.share.line.\(line.id)")
    }

    @MainActor
    private func renderAndShare() {
        guard !selection.selectedText.isEmpty else { return }
        let image = LyricsShareCardRenderer.render(
            text: selection.selectedText, track: presentation.track, artwork: artwork, colors: presentation.colors
        )
        shareRequest = ShareRequest(image: image, text: selection.selectedText, includeLink: includeLink)
    }

    private func prepareShare() async {
        guard let request = shareRequest else { return }
        var link: URL?
        if request.includeLink, let container, let serverID = presentation.serverID,
           presentation.track.usesSubsonicID, container.serverState.isOnline,
           container.serverState.activeServer?.id == serverID {
            let result = await container.trackSharingService.prepareShare(
                for: presentation.track, serverIsReachable: true, expectedServerID: serverID
            )
            if case .publicLink(let url) = result, container.serverState.activeServer?.id == serverID {
                link = url
            }
        }
        guard !Task.isCancelled, shareRequest?.id == request.id else { return }
        shareRequest = nil
        shareContent = ShareContent(image: request.image, text: request.text, url: link)
    }
}

@MainActor
enum LyricsShareCardRenderer {
    static func render(text: String, track: DisplayableSong, artwork: PlatformImage?, colors: [Color]) -> UIImage? {
        let renderer = ImageRenderer(content:
            LyricsShareCard(text: text, track: track, artwork: artwork, colors: colors)
                .frame(width: 360)
                .fixedSize(horizontal: false, vertical: true)
                .environment(\.colorScheme, .dark)
        )
        renderer.scale = 3
        return renderer.uiImage
    }
}

private struct LyricsShareCard: View {
    let text: String
    let track: DisplayableSong
    let artwork: PlatformImage?
    let colors: [Color]

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text(text)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                Group {
                    if let artwork {
                        Image(platformImage: artwork).resizable().scaledToFill()
                    } else {
                        Image(systemName: "music.note").frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(.white.opacity(0.15))
                    }
                }
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 5))

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).font(.subheadline.weight(.bold)).lineLimit(1)
                    if let artist = track.artist, !artist.isEmpty {
                        Text(artist).font(.caption).lineLimit(1).opacity(0.8)
                    }
                    Text("SoulStream").font(.caption2.weight(.semibold)).opacity(0.7)
                }
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            LinearGradient(colors: PlayerBackgroundPalette.colors(from: colors), startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(.black.opacity(0.32))
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
