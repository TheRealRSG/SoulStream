import SwiftUI
import WidgetKit
import UIKit

private struct LibraryEntry: TimelineEntry {
    let date: Date
    let snapshot: SoulStreamWidgetSnapshot
}

private struct LibraryProvider: TimelineProvider {
    func placeholder(in context: Context) -> LibraryEntry {
        LibraryEntry(date: .now, snapshot: SoulStreamWidgetSnapshot(serverID: nil, recentlyPlayed: [
            SoulStreamWidgetAlbum(id: "sample", title: "Recently Played", artist: "SoulStream", coverID: nil, artwork: nil)
        ]))
    }
    func getSnapshot(in context: Context, completion: @escaping (LibraryEntry) -> Void) {
        completion(LibraryEntry(date: .now, snapshot: SoulStreamWidgetStorage.read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<LibraryEntry>) -> Void) {
        completion(Timeline(entries: [LibraryEntry(date: .now, snapshot: SoulStreamWidgetStorage.read())],
                            policy: .after(Date().addingTimeInterval(3600))))
    }
}

private struct LibraryWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    let entry: LibraryEntry

    private var accent: Color {
        colorScheme == .dark ? Color(red: 92 / 255, green: 225 / 255, blue: 230 / 255)
            : Color(red: 11 / 255, green: 126 / 255, blue: 140 / 255)
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Label(entry.snapshot.currentTitle ?? "Open SoulStream", systemImage: "music.note")
            case .accessoryCircular:
                Image(systemName: entry.snapshot.isPlaying ? "waveform" : "music.note")
                    .font(.title2)
            case .accessoryRectangular:
                VStack(alignment: .leading) {
                    Text(entry.snapshot.currentTitle ?? "SoulStream").font(.headline).lineLimit(1)
                    Text(entry.snapshot.currentArtist ?? "Open player").font(.caption).lineLimit(1)
                }
            default:
                libraryContent
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
        .widgetURL(family == .systemSmall
                   ? (entry.snapshot.recentlyPlayed.first ?? entry.snapshot.favorites.first)
                        .flatMap { SoulStreamWidgetStorage.albumURL($0, serverID: entry.snapshot.serverID) }
                        ?? SoulStreamWidgetStorage.playerURL(serverID: entry.snapshot.serverID)
                   : SoulStreamWidgetStorage.playerURL(serverID: entry.snapshot.serverID))
    }

    private var libraryContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("SoulStream", systemImage: "music.note")
                    .font(.caption.weight(.bold)).foregroundStyle(accent)
                Spacer(minLength: 0)
                if family == .systemMedium, entry.snapshot.currentTitle != nil,
                   let url = SoulStreamWidgetStorage.playerURL(serverID: entry.snapshot.serverID, toggle: true) {
                    Link(destination: url) {
                        Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                            .foregroundStyle(accent)
                    }
                    .accessibilityLabel(entry.snapshot.isPlaying ? "Open SoulStream to pause" : "Open SoulStream to play")
                } else if entry.snapshot.isPlaying {
                    Image(systemName: "waveform").foregroundStyle(accent)
                }
            }
            if entry.snapshot.recentlyPlayed.isEmpty && entry.snapshot.favorites.isEmpty {
                Spacer(minLength: 0)
                Text(entry.snapshot.currentTitle ?? "Play music to see it here")
                    .font(.headline).lineLimit(2)
                if let artist = entry.snapshot.currentArtist { Text(artist).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                Spacer(minLength: 0)
            } else {
                if family == .systemMedium {
                    Text(entry.snapshot.recentlyPlayed.isEmpty ? "Favorites" : "Recently Played")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                HStack(alignment: .top, spacing: 10) {
                    ForEach(displayAlbums) { album in
                        if let url = SoulStreamWidgetStorage.albumURL(album, serverID: entry.snapshot.serverID) {
                            Link(destination: url) { albumView(album) }.buttonStyle(.plain)
                        } else { albumView(album) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var displayAlbums: [SoulStreamWidgetAlbum] {
        if family == .systemSmall { return Array((entry.snapshot.recentlyPlayed + entry.snapshot.favorites).prefix(1)) }
        var albums = Array(entry.snapshot.recentlyPlayed.prefix(2))
        if let favorite = entry.snapshot.favorites.first(where: { favorite in !albums.contains(where: { $0.id == favorite.id }) }) {
            albums.append(favorite)
        }
        for album in entry.snapshot.recentlyPlayed where albums.count < 3 && !albums.contains(where: { $0.id == album.id }) {
            albums.append(album)
        }
        return albums
    }

    private func albumView(_ album: SoulStreamWidgetAlbum) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            GeometryReader { geo in
                Group {
                    if let data = album.artwork, let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        ZStack { accent.opacity(0.2); Image(systemName: "music.note").foregroundStyle(accent) }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.width)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(alignment: .topTrailing) {
                    if entry.snapshot.favorites.contains(where: { $0.id == album.id }) {
                        Image(systemName: "star.fill").font(.caption2).foregroundStyle(.white)
                            .padding(4).background(.black.opacity(0.5), in: Circle()).padding(4)
                    }
                }
            }
            .frame(width: family == .systemSmall ? 64 : 56, height: family == .systemSmall ? 64 : 56)
            Text(album.title).font(.caption2.weight(.semibold)).lineLimit(1)
            if let artist = album.artist { Text(artist).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SoulStreamLibraryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SoulStreamWidgetStorage.kind, provider: LibraryProvider()) { entry in
            LibraryWidgetView(entry: entry)
        }
        .configurationDisplayName("Recently Played")
        .description("Return to recently played albums and favorites.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

private struct PlayerWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: LibraryEntry

    private var title: String { entry.snapshot.currentTitle ?? "Nothing Playing" }
    private var subtitle: String { entry.snapshot.currentArtist ?? "Open SoulStream" }
    private var hasTrack: Bool { entry.snapshot.currentTitle != nil }
    private var accent: Color { Color(red: 0.1, green: 0.68, blue: 0.7) }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Label(title, systemImage: entry.snapshot.isPlaying ? "waveform" : "music.note")
            case .accessoryCircular:
                Image(systemName: entry.snapshot.isPlaying ? "waveform" : "music.note")
                    .font(.title2)
            case .accessoryRectangular:
                VStack(alignment: .leading) {
                    Text(title).font(.headline).lineLimit(1)
                    Text(subtitle).font(.caption).lineLimit(1)
                }
            case .systemMedium:
                HStack(spacing: 12) {
                    artwork.frame(width: 76, height: 76)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Now Playing").font(.caption.weight(.bold)).foregroundStyle(accent)
                        Text(title).font(.headline).lineLimit(2)
                        Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if hasTrack, let url = SoulStreamWidgetStorage.playerURL(serverID: entry.snapshot.serverID, toggle: true) {
                        Link(destination: url) {
                            Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title3).foregroundStyle(accent)
                        }
                        .accessibilityLabel(entry.snapshot.isPlaying ? "Open SoulStream to pause" : "Open SoulStream to play")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: 6) {
                    artwork.frame(width: 58, height: 58)
                    Text(title).font(.caption.weight(.semibold)).lineLimit(2)
                    Text(subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
        .widgetURL(SoulStreamWidgetStorage.playerURL(serverID: entry.snapshot.serverID))
    }

    private var artwork: some View {
        GeometryReader { geometry in
            Group {
                if let data = entry.snapshot.currentArtwork, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    ZStack {
                        accent.opacity(0.2)
                        Image(systemName: "music.note").foregroundStyle(accent)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }
}

private struct SoulStreamPlayerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SoulStreamWidgetStorage.playerKind, provider: LibraryProvider()) { entry in
            PlayerWidgetView(entry: entry)
        }
        .configurationDisplayName("Now Playing")
        .description("See what's playing and return to the player.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

@main
struct SoulStreamWidgets: WidgetBundle {
    var body: some Widget {
        SoulStreamLibraryWidget()
        SoulStreamPlayerWidget()
    }
}
