import SwiftUI
import SwiftSonic

struct HomeFavoriteSongsSection: View {
    let songs: [Song]
    @Environment(\.appContainer) private var container
    @Environment(PlaylistAddition.self) private var playlistAddition

    var body: some View {
        if !songs.isEmpty {
            VStack(alignment: .leading, spacing: SoulStreamSpacing.s) {
                NavigationLink(value: HomeDestination.libraryFavorites) {
                    HStack {
                        Text("Your Favorite Songs").font(.soulStreamShelfTitle)
                        Spacer()
                        Image(systemName: "chevron.right").font(.headline).foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                let tracks = songs.map { DisplayableSong(from: $0) }
                ForEach(Array(tracks.prefix(3).enumerated()), id: \.element.id) { index, song in
                    SongRow(song: song, index: index + 1, showCoverArt: true, isFavorite: true, trailingAccessory: .menu,
                            onAddToPlaylist: playlistAddition.present, onTap: {
                        Task {
                            await container?.toastService.perform {
                                try await container?.playerService.play(tracks: tracks, startIndex: index)
                            }
                        }
                    })
                }
            }
            .padding(.horizontal, SoulStreamSpacing.l)
            .accessibilityIdentifier("home.favoriteSongs")
        }
    }
}

struct HomeListenNowSection: View {
    let albums: [AlbumID3]
    var onPlay: (AlbumID3) -> Void = { _ in }

    var body: some View {
        if !albums.isEmpty {
            SoulStreamShelf {
                SoulStreamCarouselHeaderLink("Listen Now", itemCount: albums.count) {
                    AlbumCarouselCollectionView("Listen Now", albums: albums)
                }
            } content: {
                ForEach(Array(albums.prefix(SoulStreamCarouselMetrics.previewLimit).enumerated()), id: \.element.id) { index, album in
                    ListenNowAlbumCard(album: album, isFeatured: index == 0, onPlay: onPlay)
                }
            }
            .accessibilityIdentifier("home.listenNow")
        }
    }
}

struct HomeAlbumSection: View {
    let title: LocalizedStringResource
    let albums: [AlbumID3]
    var identifier: String = ""

    var body: some View {
        if !albums.isEmpty {
            SoulStreamShelf {
                SoulStreamCarouselHeaderLink(title, itemCount: albums.count) {
                    AlbumCarouselCollectionView(title, albums: albums)
                }
            } content: {
                ForEach(Array(albums.prefix(SoulStreamCarouselMetrics.previewLimit))) { album in
                    AlbumShelfCard(album: album)
                }
            }
            .accessibilityIdentifier(identifier)
        }
    }
}
