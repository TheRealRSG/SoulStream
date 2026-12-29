import SwiftUI
import SwiftSonic

struct WrappedYearlyListView: View {
    @Environment(\.appContainer) private var container
    @State private var playlists: [WrappedYearlyPlaylist] = []
    @State private var isLoading = true

    private var visiblePlaylists: [WrappedYearlyPlaylist] {
        guard container?.serverState.isOnline == false else { return playlists }
        return (container?.offlineLibrary.snapshot.playlists ?? []).compactMap { playlist in
            let prefix = WrappedPlaylistService.wrappedPlaylistNamePrefix
            guard playlist.name.hasPrefix(prefix), let year = Int(playlist.name.dropFirst(prefix.count)) else { return nil }
            return WrappedYearlyPlaylist(id: playlist.id, year: year, name: playlist.name, coverArtId: playlist.coverArt)
        }
    }

    private var currentYear: Int {
        Calendar.current.component(.year, from: Date())
    }

    private var hasCurrentYearPlaylist: Bool {
        visiblePlaylists.contains { $0.year == currentYear }
    }

    private var currentYearMonths: [(year: Int, month: Int)] {
        let calendar = Calendar.current
        let month = calendar.component(.month, from: Date())
        return (1...month).reversed().map { (currentYear, $0) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SoulStreamSpacing.l) {
                if isLoading && container?.serverState.isOnline != false {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, SoulStreamSpacing.xxxxl)
                } else if playlists.isEmpty && hasCurrentYearPlaylist {
                    emptyState
                } else {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 140, maximum: 200), spacing: SoulStreamSpacing.s)],
                        spacing: SoulStreamSpacing.s
                    ) {
                        if !hasCurrentYearPlaylist {
                            WrappedRecapMonthCard(period: .year(currentYear))
                        }
                        ForEach(visiblePlaylists) { playlist in
                            WrappedYearlyCard(playlist: playlist)
                        }
                        ForEach(currentYearMonths, id: \.month) { item in
                            WrappedRecapMonthCard(
                                period: .month(year: item.year, month: item.month)
                            )
                        }
                    }

                    NavigationLink {
                        WrappedView()
                    } label: {
                        HStack(spacing: SoulStreamSpacing.s) {
                            Image(systemName: "chart.bar.fill")
                                .font(.title2)
                                .foregroundStyle(Color.soulStreamAccent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("View Listening Stats")
                                    .font(.soulStreamCellTitle)
                                    .foregroundStyle(.primary)
                                Text("Monthly and annual breakdowns")
                                    .font(.soulStreamCaption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(SoulStreamSpacing.m)
                        .background(Color.soulStreamAccent.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: SoulStreamCornerRadius.standard, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(SoulStreamSpacing.l)
        }
        .soulStreamContentWidth()
        .navigationTitle("Wrapped")
        .task(id: container?.serverState.accessSnapshot) {
            guard let container,
                  let serverId = container.serverState.activeServer?.id.uuidString else {
                isLoading = false
                return
            }
            guard container.serverState.isOnline else { isLoading = false; return }
            playlists = await container.wrappedPlaylistService.fetchYearlyPlaylists(serverId: serverId)
            isLoading = false
        }
    }

    private var emptyState: some View {
        VStack(spacing: SoulStreamSpacing.s) {
            Image(systemName: "waveform")
                .font(.largeTitle)
                .foregroundStyle(Color.soulStreamAccent.opacity(0.5))
            Text("No Wrapped playlists yet.")
                .font(.soulStreamCellTitle)
            Text("Your Wrapped \(currentYear) will be available on December 28.")
                .font(.soulStreamCaption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, SoulStreamSpacing.xxxxl)
    }
}
