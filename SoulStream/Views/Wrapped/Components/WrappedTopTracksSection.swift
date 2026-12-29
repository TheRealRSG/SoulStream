import SwiftUI
import OSLog

struct WrappedTopTracksSection: View {
    let tracks: [TopTrackEntry]

    @Environment(\.appContainer) private var container

    var body: some View {
        VStack(alignment: .leading, spacing: SoulStreamSpacing.s) {
            Text("Top Tracks")
                .font(.soulStreamSectionTitle)
            if tracks.isEmpty {
                emptyLabel("No track data for this period.")
            } else {
                let visible = Array(tracks.prefix(10))
                VStack(spacing: 0) {
                    ForEach(Array(visible.enumerated()), id: \.element.id) { index, track in
                        trackRow(track)
                        if index < visible.count - 1 {
                            Divider()
                                .padding(.leading, SoulStreamSpacing.m + 28 + SoulStreamSpacing.m + 44 + SoulStreamSpacing.m)
                        }
                    }
                }
            }
        }
    }

    private func trackRow(_ track: TopTrackEntry) -> some View {
        Button {
            Task {
                guard let container else { return }
                let song = DisplayableSong(
                    id: track.trackId,
                    title: track.title,
                    artist: track.artistName,
                    albumId: nil,
                    albumName: track.albumTitle,
                    artistId: nil,
                    genre: nil,
                    duration: 0,
                    trackNumber: nil,
                    isDownloaded: false,
                    coverArtId: track.trackId,
                    audioFormat: nil,
                    replayGainTrackGain: nil,
                    replayGainTrackPeak: nil,
                    replayGainAlbumGain: nil,
                    replayGainAlbumPeak: nil,
                    replayGainBaseGain: nil,
                    replayGainFallbackGain: nil
                )
                do {
                    try await container.playerService.play(tracks: [song], startIndex: 0)
                } catch {
                    Logger.player.error("[PLAYBACK] play failed: \(error, privacy: .public)")
                }
            }
        } label: {
            HStack(spacing: SoulStreamSpacing.m) {
                ZStack {
                    Circle()
                        .fill(track.rank <= 3 ? medalColor(for: track.rank) : Color.soulStreamAccent.opacity(0.15))
                        .frame(width: 28, height: 28)
                    Text("\(track.rank)")
                        .font(.system(.caption, design: .rounded, weight: .heavy))
                        .foregroundStyle(track.rank <= 3 ? Color.black : Color.soulStreamAccent)
                }
                .frame(width: 28)
                CoverArtCard(id: track.trackId, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.soulStreamCellTitle)
                        .lineLimit(1)
                    Text(track.artistName)
                        .font(.soulStreamCaption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(track.playCount.plural("play", "plays"))
                    .font(.soulStreamCaption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, SoulStreamSpacing.s)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func medalColor(for rank: Int) -> Color {
        switch rank {
        case 1: return WrappedYearPalette.medalGold
        case 2: return WrappedYearPalette.medalSilver
        case 3: return WrappedYearPalette.medalBronze
        default: return SoulStreamColors.accent
        }
    }

    private func emptyLabel(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.soulStreamCaption)
            .foregroundStyle(.secondary)
    }
}
