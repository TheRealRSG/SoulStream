import Foundation

nonisolated enum SoulSyncError: Error, Equatable, Sendable {
    case badURL
    case unauthorized
    case htmlResponse
    case cancelled
    case offline
    case api(code: String, message: String)
    case transport(String)
    case decoding(String)

    /// User-facing text. Search currently showed `localizedDescription`, which
    /// for this enum is the opaque NSError form ("SoulSyncError error 7").
    var userMessage: String {
        switch self {
        case .badURL:
            String(localized: "That does not look like a valid address.")
        case .unauthorized:
            String(localized: "The API key was rejected.")
        case .htmlResponse:
            String(localized: "The server returned a web page, not SoulSync data.")
        case .cancelled:
            String(localized: "The request was cancelled.")
        case .offline:
            UserFacingError.noNetwork.displayMessage
        case .api(_, let message):
            message
        case .transport:
            String(localized: "Couldn't reach SoulSync.")
        case .decoding:
            String(localized: "Couldn't read SoulSync's response.")
        }
    }

    var isAlreadyOnWishlist: Bool {
        switch self {
        case .api(let code, let message):
            let normalizedCode = code.uppercased()
            if normalizedCode == "CONFLICT" || normalizedCode == "HTTP_409" { return true }
            let text = message.lowercased()
            return text.contains("already") && (text.contains("wishlist") || text.contains("wish list"))
        case .transport(let message):
            return message.contains("HTTP 409")
        default:
            return false
        }
    }

    static func userMessage(for error: Error) -> String {
        if let error = error as? SoulSyncError { return error.userMessage }
        return error.localizedDescription
    }
}

extension SoulSyncError: LocalizedError {
    var errorDescription: String? { userMessage }
}

nonisolated struct SoulSyncAPIErrorBody: Decodable, Sendable, Equatable {
    let code: String?
    let message: String?

    enum CodingKeys: String, CodingKey {
        case code, message
    }

    init(code: String?, message: String?) {
        self.code = code
        self.message = message
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let string = try? container.decodeIfPresent(String.self, forKey: .code) {
            code = string
        } else if let number = try? container.decodeIfPresent(Int.self, forKey: .code) {
            code = String(number)
        } else {
            code = nil
        }
        message = try container.decodeIfPresent(String.self, forKey: .message)
    }
}

nonisolated struct SoulSyncPagination: Decodable, Sendable, Equatable {
    let page: Int?
    let limit: Int?
    let total: Int?
    let totalPages: Int?
    let hasNext: Bool?
    let hasPrev: Bool?

    enum CodingKeys: String, CodingKey {
        case page, limit, total
        case totalPages = "total_pages"
        case hasNext = "has_next"
        case hasPrev = "has_prev"
    }
}

nonisolated struct SoulSyncEnvelope<T: Decodable & Sendable>: Decodable, Sendable {
    let success: Bool
    let data: T?
    let error: SoulSyncAPIErrorBody?
    let pagination: SoulSyncPagination?

    enum CodingKeys: String, CodingKey {
        case success, data, error, pagination
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        success = try container.decodeIfPresent(Bool.self, forKey: .success) ?? true
        data = try container.decodeIfPresent(T.self, forKey: .data)
        pagination = try container.decodeIfPresent(SoulSyncPagination.self, forKey: .pagination)
        if let object = try? container.decodeIfPresent(SoulSyncAPIErrorBody.self, forKey: .error) {
            error = object
        } else if let message = try? container.decodeIfPresent(String.self, forKey: .error) {
            error = SoulSyncAPIErrorBody(code: nil, message: message)
        } else {
            error = nil
        }
    }
}

nonisolated struct SoulSyncSystemStatus: Decodable, Sendable, Equatable {
    let uptime: String?
    let uptimeSeconds: Int?
    let services: [String: Bool]?

    enum CodingKeys: String, CodingKey {
        case uptime
        case uptimeSeconds = "uptime_seconds"
        case services
    }
}

nonisolated struct SoulSyncSearchTrack: Decodable, Sendable, Equatable, Identifiable, Hashable {
    let id: String
    let name: String
    let artists: [String]
    let album: String?
    let durationMs: Int?
    let popularity: Int?
    let previewURL: String?
    let imageURL: String?
    let releaseDate: String?

    enum CodingKeys: String, CodingKey {
        case id, name, artists, album, popularity
        case durationMs = "duration_ms"
        case previewURL = "preview_url"
        case imageURL = "image_url"
        case releaseDate = "release_date"
    }

    var artistLine: String { artists.joined(separator: ", ") }
}

nonisolated struct SoulSyncSearchAlbum: Decodable, Sendable, Equatable, Identifiable, Hashable {
    let id: String
    let name: String
    let artists: [String]
    let releaseDate: String?
    let totalTracks: Int?
    let albumType: String?
    let imageURL: String?

    enum CodingKeys: String, CodingKey {
        case id, name, artists
        case releaseDate = "release_date"
        case totalTracks = "total_tracks"
        case albumType = "album_type"
        case imageURL = "image_url"
    }

    var artistLine: String { artists.joined(separator: ", ") }
}

nonisolated struct SoulSyncSearchArtist: Decodable, Sendable, Equatable, Identifiable, Hashable {
    let id: String
    let name: String
    let popularity: Int?
    let genres: [String]?
    let followers: Int?
    let imageURL: String?

    enum CodingKeys: String, CodingKey {
        case id, name, popularity, genres, followers
        case imageURL = "image_url"
    }
}

nonisolated struct SoulSyncTrackSearchData: Decodable, Sendable {
    let tracks: [SoulSyncSearchTrack]
    let source: String?
}

nonisolated struct SoulSyncAlbumSearchData: Decodable, Sendable {
    let albums: [SoulSyncSearchAlbum]
    let source: String?
}

nonisolated struct SoulSyncArtistSearchData: Decodable, Sendable {
    let artists: [SoulSyncSearchArtist]
    let source: String?
}

nonisolated struct SoulSyncWishlistTrack: Decodable, Sendable, Equatable, Identifiable, Hashable {
    let id: Int
    let spotifyTrackId: String?
    let trackName: String
    let artistName: String
    let albumName: String?
    let failureReason: String?
    let retryCount: Int?
    let lastAttempted: String?
    let dateAdded: String?
    let sourceType: String?
    let profileId: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case spotifyTrackId = "spotify_track_id"
        case trackName = "track_name"
        case artistName = "artist_name"
        case albumName = "album_name"
        case failureReason = "failure_reason"
        case retryCount = "retry_count"
        case lastAttempted = "last_attempted"
        case dateAdded = "date_added"
        case sourceType = "source_type"
        case profileId = "profile_id"
    }

    var removalID: String { spotifyTrackId?.isEmpty == false ? spotifyTrackId! : String(id) }
}

nonisolated struct SoulSyncWishlistData: Decodable, Sendable {
    let tracks: [SoulSyncWishlistTrack]
}

nonisolated struct SoulSyncDownloadTask: Decodable, Sendable, Equatable, Identifiable, Hashable {
    let id: String
    let status: String
    let trackName: String?
    let artistName: String?
    let albumName: String?
    let username: String?
    let filename: String?
    let progress: Int?
    let size: Int?
    let error: String?
    let retryCount: Int?

    enum CodingKeys: String, CodingKey {
        case id, status, username, filename, progress, size, error
        case trackName = "track_name"
        case artistName = "artist_name"
        case albumName = "album_name"
        case retryCount = "retry_count"
    }
}

nonisolated struct SoulSyncDownloadsData: Decodable, Sendable {
    let downloads: [SoulSyncDownloadTask]
}

nonisolated struct SoulSyncWatchlistArtist: Decodable, Sendable, Equatable, Identifiable, Hashable {
    let id: Int
    let spotifyArtistId: String?
    let artistName: String
    let imageURL: String?

    enum CodingKeys: String, CodingKey {
        case id
        case spotifyArtistId = "spotify_artist_id"
        case artistName = "artist_name"
        case imageURL = "image_url"
    }
}

nonisolated struct SoulSyncWatchlistData: Decodable, Sendable {
    let artists: [SoulSyncWatchlistArtist]
}

nonisolated struct SoulSyncSearchRequest: Encodable, Sendable {
    let query: String
    let source: String
    let limit: Int
}

nonisolated struct SoulSyncWishlistArtistCredit: Encodable, Sendable {
    let name: String
}

nonisolated struct SoulSyncWishlistAlbumCredit: Encodable, Sendable {
    let name: String
    let albumType: String

    enum CodingKeys: String, CodingKey {
        case name
        case albumType = "album_type"
    }
}

nonisolated struct SoulSyncWishlistTrackData: Encodable, Sendable {
    let id: String
    let name: String
    let artists: [SoulSyncWishlistArtistCredit]
    let album: SoulSyncWishlistAlbumCredit?
    let durationMs: Int?
    let popularity: Int?
    let previewURL: String?
    let imageURL: String?
    let releaseDate: String?

    enum CodingKeys: String, CodingKey {
        case id, name, artists, album, popularity
        case durationMs = "duration_ms"
        case previewURL = "preview_url"
        case imageURL = "image_url"
        case releaseDate = "release_date"
    }

    init(
        id: String,
        name: String,
        artists: [SoulSyncWishlistArtistCredit],
        album: SoulSyncWishlistAlbumCredit?,
        durationMs: Int? = nil,
        popularity: Int? = nil,
        previewURL: String? = nil,
        imageURL: String? = nil,
        releaseDate: String? = nil
    ) {
        self.id = id
        self.name = name
        self.artists = artists
        self.album = album
        self.durationMs = durationMs
        self.popularity = popularity
        self.previewURL = previewURL
        self.imageURL = imageURL
        self.releaseDate = releaseDate
    }

    init(track: SoulSyncSearchTrack) {
        self.init(
            id: track.id,
            name: track.name,
            artists: track.artists.map { SoulSyncWishlistArtistCredit(name: $0) },
            album: track.album.map { SoulSyncWishlistAlbumCredit(name: $0, albumType: "album") },
            durationMs: track.durationMs,
            popularity: track.popularity,
            previewURL: track.previewURL,
            imageURL: track.imageURL,
            releaseDate: track.releaseDate
        )
    }
}

nonisolated struct SoulSyncWishlistAddRequest: Encodable, Sendable {
    let trackData: SoulSyncWishlistTrackData
    let spotifyTrackData: SoulSyncWishlistTrackData
    let failureReason: String
    let sourceType: String

    enum CodingKeys: String, CodingKey {
        case trackData = "track_data"
        case spotifyTrackData = "spotify_track_data"
        case failureReason = "failure_reason"
        case sourceType = "source_type"
    }
}

nonisolated struct SoulSyncWatchlistAddRequest: Encodable, Sendable {
    let artistId: String
    let artistName: String

    enum CodingKeys: String, CodingKey {
        case artistId = "artist_id"
        case artistName = "artist_name"
    }
}

nonisolated struct SoulSyncWishlistProcessRequest: Encodable, Sendable {
    let trackIds: [String]?

    enum CodingKeys: String, CodingKey {
        case trackIds = "track_ids"
    }
}

nonisolated struct SoulSyncDownloadCancelRequest: Encodable, Sendable {
    let username: String?
}
