import SwiftUI

struct LocalMusicCollectionView: View {
    let group: LocalMusicGroup
    let category: LocalMusicCategory
    @Environment(\.appContainer) private var container
    @Environment(\.colorScheme) private var colorScheme
    @Environment(ArtworkImageCache.self) private var artworkCache
    @Environment(DominantColorExtractor.self) private var colorExtractor
    @State private var coverImage: PlatformImage?
    @State private var dominantColor: Color = .clear

    private var tracks: [LocalMusicTrack] {
        (container?.localMusic.snapshot.tracks ?? []).filter {
            LocalMusicGroup.key(for: $0, category: category) == group.id
        }.sorted {
            let left = ($0.song.albumName ?? "", $0.song.discNumber ?? 1, $0.song.trackNumber ?? Int.max, $0.song.title)
            let right = ($1.song.albumName ?? "", $1.song.discNumber ?? 1, $1.song.trackNumber ?? Int.max, $1.song.title)
            return left < right
        }
    }

    private var artworkID: String { tracks.first?.song.coverArtId ?? tracks.first?.id ?? group.artworkID }
    private var palette: AlbumDetailPalette { AlbumDetailPalette(dominantColor: dominantColor, appearance: colorScheme) }

    var body: some View {
        ScrollView {
            VStack(spacing: SoulStreamSpacing.xl) {
                if category == .albums {
                    AlbumArtworkSection(coverArtId: artworkID, coverImage: coverImage, albumName: group.name)
                    AlbumMetadataSection(albumName: group.name, artistName: tracks.first?.song.artist,
                                         artistId: nil, year: nil, genre: nil, isLoading: false, isOffline: true)
                } else {
                    LocalMusicArtwork(id: artworkID, isArtist: true)
                        .frame(width: 200, height: 200)
                    Text(group.name)
                        .font(.largeTitle.bold())
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, SoulStreamSpacing.l)
                }

                LocalMusicPlaybackControls(tracks: tracks, foregroundColor: palette.contentColor)
                    .padding(.horizontal, SoulStreamSpacing.l)

                if category == .artists {
                    VStack(alignment: .leading, spacing: SoulStreamSpacing.m) {
                        Text("Albums").font(.soulStreamShelfTitle)
                        LocalMusicGrid(groups: LocalMusicGroup.groups(in: tracks, category: .albums), category: .albums)
                    }
                    .padding(.horizontal, SoulStreamSpacing.l)
                }

                LazyVStack(alignment: .leading, spacing: 0) {
                    if category == .artists {
                        Text("Songs").font(.soulStreamShelfTitle)
                            .padding(.bottom, SoulStreamSpacing.m)
                    }
                    LocalMusicTrackRows(tracks: tracks, showCoverArt: category == .artists,
                                        titleColor: palette.contentColor, secondaryColor: palette.secondaryContentColor,
                                        showsDividers: true)
                }
                .padding(.horizontal, SoulStreamSpacing.l)
                .soulStreamSongSwipeContainer()
            }
            .padding(.top, SoulStreamSpacing.l)
            .padding(.bottom, SoulStreamSpacing.xxl)
            .frame(maxWidth: .infinity)
        }
        .miniPlayerBottomMargin()
        .soulStreamHideTopScrollEdgeEffect()
        .soulStreamContentWidth()
        .environment(\.soulStreamPlayingAccent, palette.contentColor)
        .environment(\.colorScheme, palette.preferredContentScheme ?? colorScheme)
        .background(AlbumDetailPageBackground(palette: palette))
        .foregroundStyle(palette.contentColor)
        .tint(palette.contentColor)
        .toolbarTitleDisplayMode(.inline)
        .toolbarColorScheme(palette.preferredContentScheme, for: .navigationBar)
        .refreshable { await container?.localMusic.refresh() }
        .task(id: artworkID) {
            let id = artworkID
            let image = await artworkCache.load(coverArtId: id, tier: .hero)
            guard !Task.isCancelled else { return }
            coverImage = image
            dominantColor = colorExtractor.dominantColor(for: id, image: image)
        }
    }
}

struct LocalMusicPlaybackControls: View {
    let tracks: [LocalMusicTrack]
    var foregroundColor: Color = .soulStreamAccent
    @Environment(\.appContainer) private var container
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: SoulStreamSpacing.m))
            : AnyLayout(HStackLayout(spacing: SoulStreamSpacing.m))
        layout {
            Button { play(shuffled: false) } label: {
                Label("Play", systemImage: "play.fill")
                    .frame(maxWidth: .infinity).padding(.vertical, SoulStreamSpacing.s)
            }
            .accessibilityIdentifier("localMusic.play")
            Button { play(shuffled: true) } label: {
                Label("Shuffle", systemImage: "shuffle")
                    .frame(maxWidth: .infinity).padding(.vertical, SoulStreamSpacing.s)
            }
            .accessibilityIdentifier("localMusic.shuffle")
        }
        .buttonStyle(.bordered)
        .tint(foregroundColor)
        .disabled(!tracks.contains(where: \.isAvailable))
    }

    private func play(shuffled: Bool) {
        let tracks = tracks
        HapticFeedback.medium.trigger()
        Task {
            await container?.toastService.perform {
                try await container?.playerService.play(preparingQueue: {
                    try LocalMusicTrack.playbackQueue(tracks, order: shuffled ? .shuffled : .ordered)
                })
            }
        }
    }
}

struct LocalMusicTrackRows: View {
    let tracks: [LocalMusicTrack]
    var showCoverArt = true
    var titleColor: Color = .primary
    var secondaryColor: Color = .secondary
    var showsDividers = false
    @Environment(\.appContainer) private var container

    var body: some View {
        ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
            SongRow(song: track.song, index: index + 1, showCoverArt: showCoverArt,
                    showArtist: showCoverArt,
                    secondaryText: track.isAvailable ? nil : String(localized: "Unavailable on this device", table: "LocalMusic"),
                    titleColor: track.isAvailable ? titleColor : secondaryColor,
                    secondaryColor: secondaryColor, trailingAccessory: .menu,
                    onTap: { play(track) })
                .padding(.vertical, SoulStreamSpacing.s)
                .id(track.id)
            if showsDividers && index < tracks.count - 1 {
                Divider().overlay(secondaryColor.opacity(0.12))
                    .padding(.leading, showCoverArt ? 52 : 36)
            }
        }
    }

    private func play(_ track: LocalMusicTrack) {
        let tracks = tracks
        Task {
            await container?.toastService.perform {
                try await container?.playerService.play(preparingQueue: {
                    try LocalMusicTrack.playbackQueue(tracks, startingAt: track.id)
                })
            }
        }
    }
}
