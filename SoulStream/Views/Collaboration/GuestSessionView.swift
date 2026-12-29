import SwiftUI
import SwiftSonic

struct GuestSessionView: View {
    @Environment(\.appContainer) private var container
    @State private var query = ""
    @State private var localResults: [CollaborativeTrack] = []

    private var session: CollaborativeSessionService? { container?.collaborativeSession }

    var body: some View {
        NavigationStack {
            List {
                if let session {
                    Section {
                        Text(session.statusMessage ?? "Connecting…")
                            .foregroundStyle(.secondary)
                    }
                    if let snapshot = session.snapshot {
                        Section("Now Playing") {
                            if let track = snapshot.nowPlaying {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(track.title).font(.soulStreamCellTitle)
                                    Text(track.artist ?? "").font(.soulStreamCaption).foregroundStyle(.secondary)
                                }
                            } else {
                                Text("Nothing playing").foregroundStyle(.secondary)
                            }
                            if snapshot.allowsGuestControls {
                                HStack {
                                    Button("Previous", systemImage: "backward.fill") {
                                        session.sendPlayback(.previous)
                                    }
                                    Button(snapshot.isPlaying ? "Pause" : "Play", systemImage: snapshot.isPlaying ? "pause.fill" : "play.fill") {
                                        session.sendPlayback(.playPause)
                                    }
                                    Button("Next", systemImage: "forward.fill") {
                                        session.sendPlayback(.next)
                                    }
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        Section("Queue") {
                            ForEach(Array(snapshot.queue.enumerated()), id: \.offset) { index, track in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                    Text(track.artist ?? "")
                                        .font(.soulStreamCaption)
                                        .foregroundStyle(.secondary)
                                }
                                .opacity(index == snapshot.currentIndex ? 1 : 0.8)
                            }
                        }
                    }

                    Section("Add from Host Library") {
                        ForEach(session.guestSearchResults) { track in
                            trackRow(track, session: session)
                        }
                    }

                    if !localResults.isEmpty {
                        Section("Add from This iPhone") {
                            ForEach(localResults) { track in
                                trackRow(track, session: session)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Passenger Queue")
            .searchable(text: $query, prompt: "Search songs")
            .onSubmit(of: .search) { Task { await search() } }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Leave") { session?.dismissGuestExperience() }
                }
            }
        }
    }

    @ViewBuilder
    private func trackRow(_ track: CollaborativeTrack, session: CollaborativeSessionService) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).font(.soulStreamCellTitle)
                Text(track.artist ?? "").font(.soulStreamCaption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Play Next") { session.requestTrack(track, playNext: true) }
            Button("Queue") { session.requestTrack(track, playNext: false) }
        }
    }

    private func search() async {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty, let session else { return }
        await session.searchHostLibrary(term)
        localResults = await searchOwnLibrary(term)
    }

    private func searchOwnLibrary(_ query: String) async -> [CollaborativeTrack] {
        guard let container else { return [] }
        var results: [CollaborativeTrack] = []
        if let search = try? await container.libraryService.search(query) {
            results.append(contentsOf: (search.song ?? []).map { CollaborativeTrack(song: DisplayableSong(from: $0)) })
        }
        let local = container.localMusic.snapshot.tracks.map(\.song).filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || ($0.artist?.localizedCaseInsensitiveContains(query) ?? false)
        }
        results.append(contentsOf: local.map(CollaborativeTrack.init(song:)))
        return results
    }
}
