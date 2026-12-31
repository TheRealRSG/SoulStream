import SwiftUI
import SwiftData
import SwiftSonic

struct SearchScopeBar: View {
    @Binding var selection: LibrarySearchScope

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: SoulStreamSpacing.s) {
                HStack(spacing: SoulStreamSpacing.s) {
                    ForEach(LibrarySearchScope.allCases) { scope in
                        let isSelected = selection == scope
                        Button {
                            selection = scope
                            HapticFeedback.light.trigger()
                        } label: {
                            Text(scope.title)
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, SoulStreamSpacing.l)
                                .frame(minHeight: 44)
                                .foregroundStyle(isSelected ? Color.white : .primary)
                                .soulStreamGlass(
                                    in: Capsule(),
                                    interactive: true,
                                    tint: isSelected ? Color.soulStreamAccent : nil
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                        .accessibilityIdentifier("search.scope.\(scope.rawValue)")
                    }
                }
            }
            .padding(.horizontal, SoulStreamSpacing.l)
        }
        .clipped()
        .padding(.vertical, SoulStreamSpacing.s)
    }
}

struct SearchResultsContent: View {
    let matches: [LibrarySearchMatch]
    @Binding var scope: LibrarySearchScope
    let onAddToPlaylist: (DisplayableSong) -> Void
    let canSelectSongs: Bool
    let onSelectSongs: () -> Void
    @Environment(\.appContainer) private var container
    @Query private var favorites: [FavoriteRecord]

    private var songs: [DisplayableSong] {
        matches.compactMap { if case .song(let song) = $0 { song } else { nil } }
    }

    private var groups: [LibrarySearchScope] {
        var seen = Set<LibrarySearchScope>()
        return matches.map(\.scope).filter { seen.insert($0).inserted }
    }

    var body: some View {
        let favoriteIds = Set(favorites.filter { $0.serverId == container?.serverState.activeServer?.id }.map { "\($0.itemType):\($0.itemId)" })
        let best = scope == .all ? matches.first : nil
        if let best {
            Section {
                SearchMatchRow(match: best, songs: songs, isFavorite: favoriteIds.contains(best.id),
                               onAddToPlaylist: onAddToPlaylist)
                    .accessibilityIdentifier("search.topResult.\(best.id)")
            } header: {
                SearchResultsHeader(title: "Top Result", canSelectSongs: canSelectSongs,
                                    onSelectSongs: best.scope == .songs ? onSelectSongs : nil)
            }
        }
        ForEach(scope == .all ? groups : [scope]) { group in
            let values = matches.filter { $0.scope == group && $0.id != best?.id }
            if !values.isEmpty {
                Section {
                    ForEach(scope == .all ? Array(values.prefix(5)) : values) { match in
                        SearchMatchRow(match: match, songs: songs, isFavorite: favoriteIds.contains(match.id),
                                       onAddToPlaylist: onAddToPlaylist)
                            .accessibilityIdentifier("search.result.\(match.id)")
                    }
                    if scope == .all, values.count > 5 {
                        Button("See All") { scope = group }
                            .frame(minHeight: 44)
                    }
                } header: {
                    SearchResultsHeader(title: group.title, canSelectSongs: canSelectSongs,
                                        onSelectSongs: group == .songs && best?.scope != .songs ? onSelectSongs : nil)
                }
            }
        }
    }
}

private struct SearchResultsHeader: View {
    let title: LocalizedStringResource
    let canSelectSongs: Bool
    let onSelectSongs: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var layout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: SoulStreamSpacing.s))
            : AnyLayout(HStackLayout(spacing: SoulStreamSpacing.s))
    }

    var body: some View {
        layout {
            Text(title)
                .fixedSize(horizontal: false, vertical: true)
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
            if let onSelectSongs {
                Button("Select", action: onSelectSongs)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.soulStreamAccent)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 44, minHeight: 44)
                    .buttonStyle(.plain)
                    .disabled(!canSelectSongs)
                    .accessibilityLabel("Select Songs")
                    .accessibilityIdentifier("search.selectSongs")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textCase(nil)
    }
}

private struct SearchMatchRow: View {
    let match: LibrarySearchMatch
    let songs: [DisplayableSong]
    let isFavorite: Bool
    let onAddToPlaylist: (DisplayableSong) -> Void
    @Environment(\.appContainer) private var container

    var body: some View {
        switch match {
        case .song(let song):
            SongRow(song: song, index: 1, showCoverArt: true,
                    secondaryText: song.isLocalFile && container?.localMusic.catalog.availableSongIDs.contains(song.id) != true
                        ? String(localized: "Unavailable on this device", table: "LocalMusic") : nil,
                    isFavorite: isFavorite,
                    trailingAccessory: .menu, onAddToPlaylist: onAddToPlaylist, onTap: {
                Task {
                    await container?.toastService.perform {
                        guard let container else { return }
                        let playable = container.localMusic.catalog.playable(songs)
                        guard let index = playable.firstIndex(where: { $0.id == song.id }) else { throw LocalMusicError.unavailable }
                        try await container.playerService.play(tracks: playable, startIndex: index)
                    }
                }
            })
        case .album(let album):
            MusicAlbumLink(album: album) {
                AlbumRow(albumId: album.id, name: album.name, artist: album.artist,
                         year: album.year, coverArtId: album.coverArt)
            }
        case .artist(let artist):
            MusicArtistLink(artist: artist) { ArtistRow(artist: artist) }
        case .playlist(let playlist):
            NavigationLink(value: HomeDestination.playlist(playlist)) {
                SearchPlaylistRow(playlist: playlist)
            }
        }
    }
}

struct SearchPlaylistRow: View {
    let playlist: Playlist
    var body: some View {
        HStack(spacing: SoulStreamSpacing.m) {
            PlaylistCoverThumbnail(playlistId: playlist.id, serverId: nil,
                                   coverArtId: playlist.coverArt ?? playlist.id,
                                   title: playlist.name, size: 56)
            VStack(alignment: .leading, spacing: SoulStreamSpacing.xs) {
                Text(playlist.name).font(.soulStreamCellTitle).lineLimit(2)
                Text("\(playlist.songCount) tracks")
                    .font(.soulStreamCellSubtitle).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, SoulStreamSpacing.xs)
        .collectionContextMenu(itemType: .playlist, itemId: playlist.id, displayName: playlist.name,
                               displaySubtitle: playlist.owner ?? "", coverArtId: playlist.coverArt)
    }
}

struct SearchRetryRow: View {
    let message: String
    let retry: () -> Void
    var body: some View {
        HStack(spacing: SoulStreamSpacing.m) {
            Text(message).font(.subheadline).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Button("Retry", action: retry).frame(minHeight: 44)
        }
        .listRowSeparator(.hidden)
    }
}
