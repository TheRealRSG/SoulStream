import Foundation
import Testing
import SwiftData
@testable import SoulStream

@Suite("Widget snapshots")
struct WidgetSnapshotTests {
    @Test @MainActor func databasesRemainOutsideTheWidgetAppGroup() throws {
        let main = try ModelContainer.soulstream(inMemory: true)
        let session = try ModelContainer.session(inMemory: true)
        let index = try ModelContainer.libraryIndex(inMemory: true)
        for container in [main, session, index] {
            let config = try #require(container.configurations.first)
            #expect(config.groupAppContainerIdentifier == nil)
            #expect(!config.url.path.contains("/AppGroup/"))
        }
    }

    @Test func roundTripsWithoutServerCredentials() throws {
        let name = "widget-test-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let id = UUID()
        let album = SoulStreamWidgetAlbum(id: "album/1", title: "Album", artist: "Artist", coverID: nil, artwork: nil)
        let snapshot = SoulStreamWidgetSnapshot(serverID: id, recentlyPlayed: [album], currentTitle: "Song",
                                                currentArtwork: Data([1, 2, 3]), isPlaying: true)
        SoulStreamWidgetStorage.write(snapshot, defaults: defaults)
        #expect(SoulStreamWidgetStorage.read(defaults: defaults) == snapshot)
        let url = try #require(SoulStreamWidgetStorage.albumURL(album, serverID: id))
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.queryItems?.first(where: { $0.name == "id" })?.value == "album/1")
        #expect(components.queryItems?.first(where: { $0.name == "server" })?.value == id.uuidString)
        let control = try #require(SoulStreamWidgetStorage.playerURL(serverID: id, toggle: true))
        #expect(control.host == "widget")
        #expect(control.path == "/toggle")
        #expect(SoulStreamWidgetStorage.kind != SoulStreamWidgetStorage.playerKind)
    }

    @Test func snapshotsWithoutPlayerArtworkRemainReadable() throws {
        let json = #"{"recentlyPlayed":[],"favorites":[],"isPlaying":false}"#.data(using: .utf8)!
        let snapshot = try JSONDecoder().decode(SoulStreamWidgetSnapshot.self, from: json)
        #expect(snapshot.currentArtwork == nil)
    }
}
