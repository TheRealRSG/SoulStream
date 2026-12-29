import SwiftUI

struct SoulSyncSearchView: View {
    @Environment(\.appContainer) private var container
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var scope: Scope = .tracks
    @State private var tracks: [SoulSyncSearchTrack] = []
    @State private var albums: [SoulSyncSearchAlbum] = []
    @State private var artists: [SoulSyncSearchArtist] = []
    @State private var isSearching = false
    @State private var errorMessage: String?
    @State private var requestedIDs: Set<String> = []

    private enum Scope: String, CaseIterable, Identifiable {
        case tracks, albums, artists
        var id: String { rawValue }
        var title: String {
            switch self {
            case .tracks: "Tracks"
            case .albums: "Albums"
            case .artists: "Artists"
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let errorMessage {
                    SoulSyncDismissibleErrorBanner(text: errorMessage) {
                        self.errorMessage = nil
                    }
                }
                switch scope {
                case .tracks:
                    ForEach(tracks) { track in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(track.name).font(.soulStreamCellTitle)
                                Text(track.artistLine).font(.soulStreamCaption).foregroundStyle(.secondary)
                                if let album = track.album {
                                    Text(album).font(.soulStreamCaption2).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button(requestedIDs.contains(track.id) ? "Requested" : "Request") {
                                Task { await request(track) }
                            }
                            .disabled(requestedIDs.contains(track.id))
                        }
                    }
                case .albums:
                    ForEach(albums) { album in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(album.name).font(.soulStreamCellTitle)
                            Text(album.artistLine).font(.soulStreamCaption).foregroundStyle(.secondary)
                            if let year = album.releaseDate {
                                Text(year).font(.soulStreamCaption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                case .artists:
                    ForEach(artists) { artist in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(artist.name).font(.soulStreamCellTitle)
                                if let genres = artist.genres, !genres.isEmpty {
                                    Text(genres.prefix(3).joined(separator: ", "))
                                        .font(.soulStreamCaption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button(requestedIDs.contains(artist.id) ? "Watching" : "Watch") {
                                Task { await watch(artist) }
                            }
                            .disabled(requestedIDs.contains(artist.id))
                        }
                    }
                }
            }
            .overlay {
                if isSearching { ProgressView() }
            }
            .navigationTitle("Search SoulSync")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Search tracks, albums, artists")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    Picker("Scope", selection: $scope) {
                        ForEach(Scope.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .onSubmit(of: .search) { Task { await search() } }
            .onChange(of: scope) { _, _ in Task { await search() } }
        }
    }

    private func search() async {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        guard let client = await container?.soulSyncSettings.makeClient() else {
            errorMessage = String(localized: "Connect SoulSync in Settings.")
            return
        }
        isSearching = true
        defer { isSearching = false }
        do {
            switch scope {
            case .tracks:
                tracks = try await client.searchTracks(query: term).tracks
            case .albums:
                albums = try await client.searchAlbums(query: term).albums
            case .artists:
                artists = try await client.searchArtists(query: term).artists
            }
            errorMessage = nil
        } catch {
            errorMessage = SoulSyncError.userMessage(for: error)
        }
    }

    private func request(_ track: SoulSyncSearchTrack) async {
        guard let client = await container?.soulSyncSettings.makeClient() else { return }
        do {
            try await client.addToWishlist(track)
            requestedIDs.insert(track.id)
        } catch {
            errorMessage = SoulSyncError.userMessage(for: error)
        }
    }

    private func watch(_ artist: SoulSyncSearchArtist) async {
        guard let client = await container?.soulSyncSettings.makeClient() else { return }
        do {
            try await client.addToWatchlist(artistID: artist.id, artistName: artist.name)
            requestedIDs.insert(artist.id)
        } catch {
            errorMessage = SoulSyncError.userMessage(for: error)
        }
    }
}
