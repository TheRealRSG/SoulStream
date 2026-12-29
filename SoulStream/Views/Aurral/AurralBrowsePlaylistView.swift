import SwiftUI

struct AurralBrowsePlaylistView: View {
    let playlist: AurralBrowsePlaylist
    let client: AurralClient
    let canAccessPlaylists: Bool

    @Environment(\.appContainer) private var container
    @State private var detail: AurralBrowsePlaylistDetail?
    @State private var loadError: String?
    @State private var actionError: String?
    @State private var busy = false
    @State private var addedID: String?

    private var libraryID: String? { addedID ?? detail?.libraryPlaylistId }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: SoulStreamSpacing.l) {
                HStack(alignment: .top, spacing: SoulStreamSpacing.m) {
                    AurralCatalogArtwork(source: playlist.artworkUrl, symbol: "music.note.list", client: client)
                        .frame(width: 120, height: 120)
                        .clipShape(RoundedRectangle(cornerRadius: SoulStreamCornerRadius.standard))
                    VStack(alignment: .leading, spacing: SoulStreamSpacing.xs) {
                        Text(verbatim: playlist.name).font(.soulStreamDetailTitle)
                        if let subtitle = playlist.subtitle(loadedCount: detail?.tracks.count) {
                            Text(verbatim: subtitle).font(.soulStreamCaption).foregroundStyle(.secondary)
                        }
                        if let description = detail?.description?.trimmingCharacters(in: .whitespacesAndNewlines),
                           !description.isEmpty {
                            Text(verbatim: description)
                                .font(.soulStreamCaption).foregroundStyle(.secondary)
                                .lineLimit(2).truncationMode(.tail)
                        }
                        if libraryID != nil {
                            Label { Text("Already in library", tableName: "Aurral") } icon: { Image(systemName: "checkmark.circle") }
                                .font(.soulStreamCaption).foregroundStyle(.secondary)
                        }
                    }
                }
                if let detail {
                    if canAccessPlaylists { playlistAction }
                    Text("Tracks").font(.soulStreamShelfTitle)
                    if detail.tracks.isEmpty {
                        Text("No tracks.").foregroundStyle(.secondary)
                    }
                    ForEach(Array(detail.tracks.enumerated()), id: \.offset) { index, track in
                        HStack(spacing: SoulStreamSpacing.m) {
                            Text(verbatim: "\(index + 1)").monospacedDigit().foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: SoulStreamSpacing.xs) {
                                Text(verbatim: track.trackName).font(.soulStreamCellTitle)
                                Text(verbatim: track.artistName).font(.soulStreamCaption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            if let duration = track.durationMs, duration > 0 {
                                Text(Duration.milliseconds(duration).formatted(.time(pattern: .minuteSecond)))
                                    .font(.soulStreamCaption).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                        if index < detail.tracks.count - 1 { Divider() }
                    }
                } else if let loadError {
                    Text(verbatim: loadError).foregroundStyle(.secondary)
                    Button("Retry") { Task { await load() } }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .padding(SoulStreamSpacing.l)
        }
        .navigationTitle(Text(verbatim: playlist.name))
        .navigationBarTitleDisplayModeInline()
        .task { await load() }
        .alert("Error", isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
            Button("OK") {}
        } message: { Text(verbatim: actionError ?? "") }
    }

    private var playlistAction: some View {
        Button {
            Task { await playOrAdd() }
        } label: {
            HStack {
                if busy { ProgressView() } else { Image(systemName: libraryID == nil ? "plus" : "play.fill") }
                if libraryID == nil { Text("Add to Aurral library", tableName: "Aurral") } else { Text("Play") }
            }
            .frame(maxWidth: .infinity).padding(.vertical, SoulStreamSpacing.s)
        }
        .buttonStyle(.bordered).tint(.soulStreamAccent).disabled(busy)
    }

    private func load() async {
        loadError = nil
        do { detail = try await client.browsePlaylist(playlist) }
        catch { if !UserFacingError.isCancellation(error) { loadError = error.localizedDescription } }
    }

    private func playOrAdd() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            if let libraryID {
                guard let container else { return }
                try await container.playerService.play(preparingQueue: { [client] in
                    try await client.playbackQueue(playlistID: libraryID)
                })
            } else {
                addedID = try await client.saveBrowsePlaylist(playlist)
            }
        } catch { if !UserFacingError.isCancellation(error) { actionError = error.localizedDescription } }
    }
}
