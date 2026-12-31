import Foundation

nonisolated struct SoulStreamWidgetAlbum: Codable, Hashable, Sendable, Identifiable {
    let id: String
    let title: String
    let artist: String?
    let coverID: String?
    let artwork: Data?
}

nonisolated struct SoulStreamWidgetSnapshot: Codable, Hashable, Sendable {
    var serverID: UUID?
    var recentlyPlayed: [SoulStreamWidgetAlbum] = []
    var favorites: [SoulStreamWidgetAlbum] = []
    var currentTitle: String?
    var currentArtist: String?
    var currentArtwork: Data?
    var isPlaying = false

    static let empty = SoulStreamWidgetSnapshot(serverID: nil)
}

nonisolated enum SoulStreamWidgetStorage {
    static let suite = "group.com.limitless.soulstream"
    static let key = "widget.snapshot.v1"
    static let kind = "SoulStreamLibrary"
    static let playerKind = "SoulStreamPlayer"

    static func read(defaults: UserDefaults? = UserDefaults(suiteName: suite)) -> SoulStreamWidgetSnapshot {
        guard let data = defaults?.data(forKey: key),
              let snapshot = try? JSONDecoder().decode(SoulStreamWidgetSnapshot.self, from: data) else { return .empty }
        return snapshot
    }

    static func write(_ snapshot: SoulStreamWidgetSnapshot, defaults: UserDefaults? = UserDefaults(suiteName: suite)) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults?.set(data, forKey: key)
    }

    static func albumURL(_ album: SoulStreamWidgetAlbum, serverID: UUID?) -> URL? {
        var components = URLComponents()
        components.scheme = "soulstream"
        components.host = "widget"
        components.path = "/album"
        components.queryItems = [URLQueryItem(name: "id", value: album.id),
                                 URLQueryItem(name: "server", value: serverID?.uuidString)]
        return components.url
    }

    static func playerURL(serverID: UUID?, toggle: Bool = false) -> URL? {
        var components = URLComponents()
        components.scheme = "soulstream"
        components.host = "widget"
        components.path = toggle ? "/toggle" : "/player"
        if let serverID { components.queryItems = [URLQueryItem(name: "server", value: serverID.uuidString)] }
        return components.url
    }
}
