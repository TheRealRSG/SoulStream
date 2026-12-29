import Foundation

/// JSON payloads served to a passenger browser. Track objects never include
/// Subsonic credentials, stream URLs, or cover-art IDs that could be turned
/// into authenticated server requests.
nonisolated struct CollaborativeGuestTrackDTO: Codable, Sendable, Equatable, Identifiable {
    var id: String
    var title: String
    var artist: String?
    var albumName: String?
    var duration: TimeInterval
    var hasArtwork: Bool

    init(track: CollaborativeTrack) {
        id = track.id
        title = track.title
        artist = track.artist
        albumName = track.albumName
        duration = track.duration
        hasArtwork = track.coverArtId != nil
    }
}

nonisolated struct CollaborativeGuestSessionDTO: Codable, Sendable, Equatable {
    var sessionID: String
    var hostName: String
    var guestID: String
    var guestName: String
    var status: String
    var nowPlaying: CollaborativeGuestTrackDTO?
    var queue: [CollaborativeGuestTrackDTO]
    var currentIndex: Int
    var isPlaying: Bool
    var allowsGuestControls: Bool
    var message: String?
}

nonisolated struct CollaborativeGuestSearchDTO: Codable, Sendable, Equatable {
    var query: String
    var tracks: [CollaborativeGuestTrackDTO]
}

nonisolated struct CollaborativeGuestJoinRequest: Codable, Sendable, Equatable {
    var name: String?
}

nonisolated struct CollaborativeGuestEnqueueRequest: Codable, Sendable, Equatable {
    var trackID: String
    var playNext: Bool
}

nonisolated struct CollaborativeGuestPlaybackRequest: Codable, Sendable, Equatable {
    var command: String
}

nonisolated struct CollaborativeGuestErrorDTO: Codable, Sendable, Equatable {
    var error: String
}

nonisolated struct CollaborativeGuestOKDTO: Codable, Sendable, Equatable {
    var ok: Bool
}

nonisolated enum CollaborativeGuestAPI {
    static let approved = "approved"
    static let pending = "pending"
    static let rejected = "rejected"
    static let ended = "ended"

    static func sessionPayload(
        snapshot: CollaborativeSnapshot?,
        sessionID: String,
        hostName: String,
        guestID: String,
        guestName: String,
        status: String,
        message: String?
    ) -> CollaborativeGuestSessionDTO {
        CollaborativeGuestSessionDTO(
            sessionID: sessionID,
            hostName: snapshot?.hostName ?? hostName,
            guestID: guestID,
            guestName: guestName,
            status: status,
            nowPlaying: snapshot?.nowPlaying.map(CollaborativeGuestTrackDTO.init(track:)),
            queue: (snapshot?.queue ?? []).map(CollaborativeGuestTrackDTO.init(track:)),
            currentIndex: snapshot?.currentIndex ?? 0,
            isPlaying: snapshot?.isPlaying ?? false,
            allowsGuestControls: snapshot?.allowsGuestControls ?? false,
            message: message
        )
    }

    static func artworkPath(for trackID: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        let encoded = trackID.addingPercentEncoding(withAllowedCharacters: allowed) ?? trackID
        return "/api/artwork/\(encoded)"
    }

    static func decodeJoin(_ data: Data) -> CollaborativeGuestJoinRequest? {
        if data.isEmpty { return CollaborativeGuestJoinRequest(name: nil) }
        return try? JSONDecoder().decode(CollaborativeGuestJoinRequest.self, from: data)
    }

    static func decodeEnqueue(_ data: Data) -> CollaborativeGuestEnqueueRequest? {
        try? JSONDecoder().decode(CollaborativeGuestEnqueueRequest.self, from: data)
    }

    static func decodePlayback(_ data: Data) -> CollaborativeGuestPlaybackRequest? {
        try? JSONDecoder().decode(CollaborativeGuestPlaybackRequest.self, from: data)
    }

    /// Rejects payloads that accidentally include secrets. Used by tests and
    /// as a last-line check before a response is written.
    static func jsonContainsCredentialLeak(_ data: Data) -> Bool {
        guard let text = String(data: data, encoding: .utf8)?.lowercased() else { return false }
        let needles = ["password", "api_key", "apikey", "token=", "u=", "p=", "s=", "t=salt", "coverart.view", "stream.view"]
        return needles.contains { text.contains($0) }
    }
}

actor CollaborativeGuestRateLimiter {
    private struct Window {
        var timestamps: [Date] = []
    }

    private var enqueueWindows: [String: Window] = [:]
    private var searchWindows: [String: Window] = [:]
    private let enqueueLimit: Int
    private let searchLimit: Int
    private let interval: TimeInterval

    init(enqueueLimit: Int = 8, searchLimit: Int = 20, interval: TimeInterval = 60) {
        self.enqueueLimit = enqueueLimit
        self.searchLimit = searchLimit
        self.interval = interval
    }

    func allowEnqueue(guestID: String, now: Date = Date()) -> Bool {
        allow(guestID: guestID, now: now, limit: enqueueLimit, windows: &enqueueWindows)
    }

    func allowSearch(guestID: String, now: Date = Date()) -> Bool {
        allow(guestID: guestID, now: now, limit: searchLimit, windows: &searchWindows)
    }

    func reset() {
        enqueueWindows.removeAll()
        searchWindows.removeAll()
    }

    private func allow(
        guestID: String,
        now: Date,
        limit: Int,
        windows: inout [String: Window]
    ) -> Bool {
        var window = windows[guestID] ?? Window()
        window.timestamps.removeAll { now.timeIntervalSince($0) > interval }
        guard window.timestamps.count < limit else {
            windows[guestID] = window
            return false
        }
        window.timestamps.append(now)
        windows[guestID] = window
        return true
    }
}
