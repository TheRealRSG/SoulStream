import Foundation

nonisolated enum CollaborativeRole: String, Codable, Sendable {
    case idle
    case host
    case guest
}

nonisolated enum CollaborativeTransportKind: String, Codable, Sendable {
    case none
    case sharePlay
    case multipeer
}

nonisolated struct CollaborativeTrack: Codable, Sendable, Hashable, Identifiable {
    var id: String
    var title: String
    var artist: String?
    var albumName: String?
    var albumId: String?
    var coverArtId: String?
    var duration: TimeInterval

    init(song: DisplayableSong) {
        id = song.id
        title = song.title
        artist = song.artist
        albumName = song.albumName
        albumId = song.albumId
        coverArtId = song.coverArtId
        duration = song.duration
    }

    func asDisplayableSong() -> DisplayableSong {
        DisplayableSong(
            id: id,
            title: title,
            artist: artist,
            albumId: albumId,
            albumName: albumName,
            artistId: nil,
            genre: nil,
            duration: duration,
            trackNumber: nil,
            isDownloaded: false,
            coverArtId: coverArtId,
            audioFormat: nil,
            replayGainTrackGain: nil,
            replayGainTrackPeak: nil,
            replayGainAlbumGain: nil,
            replayGainAlbumPeak: nil,
            replayGainBaseGain: nil,
            replayGainFallbackGain: nil,
            aurralFile: nil
        )
    }
}

nonisolated struct CollaborativeSnapshot: Codable, Sendable, Equatable {
    var sessionID: String
    var hostName: String
    var nowPlaying: CollaborativeTrack?
    var queue: [CollaborativeTrack]
    var currentIndex: Int
    var isPlaying: Bool
    var allowsGuestControls: Bool
    var guestNames: [String]
}

nonisolated struct CollaborativePeer: Identifiable, Sendable, Hashable {
    var id: String
    var displayName: String
    var isBrowserGuest: Bool = false
}

nonisolated enum CollaborativeMessage: Codable, Sendable {
    case hello(name: String, token: String)
    case approval(accepted: Bool, reason: String?)
    case snapshot(CollaborativeSnapshot)
    case searchLibrary(query: String, requestID: String)
    case searchResults(requestID: String, tracks: [CollaborativeTrack])
    case enqueue(track: CollaborativeTrack, playNext: Bool)
    case playback(CollaborativePlaybackCommand)
    case ping
}

nonisolated enum CollaborativePlaybackCommand: String, Codable, Sendable {
    case playPause
    case next
    case previous
}

nonisolated struct CollaborativeJoinLink: Equatable, Sendable {
    var sessionID: String
    var peerName: String
    var token: String
    var pin: String

    static let scheme = "soulstream"
    static let legacyScheme = "minidisc"

    var url: URL {
        var components = URLComponents()
        components.scheme = Self.scheme
        components.host = "join"
        components.queryItems = [
            URLQueryItem(name: "session", value: sessionID),
            URLQueryItem(name: "peer", value: peerName),
            URLQueryItem(name: "token", value: token),
            URLQueryItem(name: "pin", value: pin)
        ]
        return components.url ?? URL(string: "soulstream://join")!
    }

    static func parse(_ url: URL) -> CollaborativeJoinLink? {
        guard let scheme = url.scheme?.lowercased(),
              scheme == Self.scheme || scheme == Self.legacyScheme else { return nil }
        let host = (url.host ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))).lowercased()
        guard host == "join" else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? {
            items.first(where: { $0.name == name })?.value?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let sessionID = value("session"), !sessionID.isEmpty,
              let token = value("token"), !token.isEmpty else { return nil }
        return CollaborativeJoinLink(
            sessionID: sessionID,
            peerName: value("peer") ?? "SoulStream",
            token: token,
            pin: value("pin") ?? ""
        )
    }

    /// In-app scanners can read the same HTTP QR shown to browser passengers.
    /// Camera apps still open the page; SoulStream extracts the Multipeer fields.
    static func parseAny(_ url: URL) -> CollaborativeJoinLink? {
        if let link = parse(url) { return link }
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? {
            items.first(where: { $0.name == name })?.value?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let token = value("t") ?? value("token")
        guard let token, !token.isEmpty else { return nil }
        return CollaborativeJoinLink(
            sessionID: value("session") ?? "",
            peerName: value("peer") ?? "SoulStream",
            token: token,
            pin: value("pin") ?? ""
        )
    }
}

nonisolated enum CollaborativeCoding {
    static func encode(_ message: CollaborativeMessage) throws -> Data {
        try JSONEncoder().encode(message)
    }

    static func decode(_ data: Data) throws -> CollaborativeMessage {
        try JSONDecoder().decode(CollaborativeMessage.self, from: data)
    }
}
