import SwiftUI
import SwiftSonic

struct AlbumCard: View {
    let album: AlbumID3

    @Environment(\.appContainer) private var container
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var cardSize: CGFloat { dynamicTypeSize.isAccessibilitySize ? 260 : 140 }

    var body: some View {
        VStack(alignment: .leading, spacing: SoulStreamSpacing.xs) {
            CoverArtCard(id: album.coverArt ?? album.id, size: cardSize)
            CoverCardMetadata(title: album.name, subtitle: album.artist)
        }
        .frame(width: cardSize)
        .lazyCollectionContextMenu(
            itemType: .album,
            itemId: album.id,
            displayName: album.name,
            displaySubtitle: album.artist ?? "",
            coverArtId: album.coverArt,
            favoriteType: .album,
            songLoader: {
                guard let c = container else { return [] }
                let loaded = try await c.libraryService.album(id: album.id)
                return (loaded.song ?? []).map { DisplayableSong(from: $0, isDownloaded: false) }
            }
        )
    }
}

struct AlbumShelfCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let album: AlbumID3
    var metadataSubtitle: String? = nil

    private var side: CGFloat { dynamicTypeSize.isAccessibilitySize ? 260 : 160 }

    var body: some View {
        MusicAlbumLink(album: album) {
            VStack(alignment: .leading, spacing: SoulStreamSpacing.xs) {
                CoverArtView(id: album.coverArt ?? album.id, size: Int(side * 2))
                    .frame(width: side, height: side)
                    .soulStreamCoverStyle(cornerRadius: SoulStreamCornerRadius.standard)
                CoverCardMetadata(
                    title: album.name,
                    subtitle: metadataSubtitle ?? album.artist
                )
            }
            .frame(width: side, alignment: .leading)
        }
        .buttonStyle(.plain)
    }
}

/// Listen Now leads with one larger pick and exposes an in-place glass play control on every card.
struct ListenNowAlbumCard: View {
    let album: AlbumID3
    var isFeatured = false
    var onPlay: (AlbumID3) -> Void = { _ in }

    @Environment(\.appContainer) private var container
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var isStartingPlayback = false

    private var side: CGFloat {
        if dynamicTypeSize.isAccessibilitySize { return 260 }
        return isFeatured ? 200 : 160
    }

    var body: some View {
        Button {
            play()
        } label: {
            VStack(alignment: .leading, spacing: SoulStreamSpacing.xs) {
                CoverArtView(id: album.coverArt ?? album.id, size: Int(side * 2))
                    .frame(width: side, height: side)
                    .soulStreamCoverStyle(cornerRadius: SoulStreamCornerRadius.standard)
                CoverCardMetadata(title: album.name, subtitle: album.artist)
            }
            .frame(width: side, alignment: .leading)
        }
        .buttonStyle(.plain)
        .disabled(isStartingPlayback)
        .overlay(alignment: .topTrailing) {
            Group {
                if isStartingPlayback {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                } else {
                    Image(systemName: "play.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 40, height: 40)
            .soulStreamGlass(in: Circle(), interactive: true, tint: SoulStreamColors.accent)
            .padding(SoulStreamSpacing.s)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .accessibilityLabel(Text("Play \(album.name)"))
        .accessibilityIdentifier("home.listenNow.play.\(album.id)")
    }

    private func play() {
        guard !isStartingPlayback, let container else { return }
        isStartingPlayback = true
        HapticFeedback.medium.trigger()
        onPlay(album)
        Task {
            defer { isStartingPlayback = false }
            await container.toastService.perform {
                let detail = try await container.libraryService.album(id: album.id)
                let songs = Self.playbackOrder(detail.song ?? []).map { DisplayableSong(from: $0) }
                guard !songs.isEmpty else {
                    container.toastService.show("No songs to play.", style: .info)
                    return
                }
                try await container.playerService.play(tracks: songs, startIndex: 0)
            }
        }
    }

    /// Album responses are not guaranteed to be track-ordered, so always start with disc 1, track 1.
    private static func playbackOrder(_ songs: [Song]) -> [Song] {
        songs.enumerated().sorted { lhs, rhs in
            let leftDisc = lhs.element.discNumber ?? 1
            let rightDisc = rhs.element.discNumber ?? 1
            if leftDisc != rightDisc { return leftDisc < rightDisc }
            let leftTrack = lhs.element.track ?? Int.max
            let rightTrack = rhs.element.track ?? Int.max
            if leftTrack != rightTrack { return leftTrack < rightTrack }
            return lhs.offset < rhs.offset
        }
        .map(\.element)
    }
}
