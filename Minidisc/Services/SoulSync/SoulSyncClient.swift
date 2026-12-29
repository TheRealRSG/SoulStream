import Foundation
import OSLog

actor SoulSyncClient {
    private let baseURL: URL
    private let apiKey: String
    private let headers: [String: String]
    private let session: URLSession

    static let requestTimeout: TimeInterval = 20

    init?(urlString: String, apiKey: String, headers: [String: String] = [:], session: URLSession = .shared) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme != nil, url.host != nil else { return nil }
        self.baseURL = url
        self.apiKey = apiKey
        self.headers = headers
        self.session = session
    }

    func systemStatus() async throws -> SoulSyncSystemStatus {
        try await get(path: "/api/v1/system/status")
    }

    func searchTracks(query: String, source: String = "auto", limit: Int = 20) async throws -> SoulSyncTrackSearchData {
        try await post(path: "/api/v1/search/tracks", body: SoulSyncSearchRequest(query: query, source: source, limit: min(limit, 50)))
    }

    func searchAlbums(query: String, limit: Int = 10) async throws -> SoulSyncAlbumSearchData {
        try await post(path: "/api/v1/search/albums", body: SoulSyncSearchRequest(query: query, source: "auto", limit: limit))
    }

    func searchArtists(query: String, limit: Int = 10) async throws -> SoulSyncArtistSearchData {
        try await post(path: "/api/v1/search/artists", body: SoulSyncSearchRequest(query: query, source: "auto", limit: limit))
    }

    func wishlist(page: Int = 1, limit: Int = 50, category: String? = nil) async throws -> (SoulSyncWishlistData, SoulSyncPagination?) {
        var query = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "limit", value: String(min(limit, 200)))
        ]
        if let category, !category.isEmpty {
            query.append(URLQueryItem(name: "category", value: category))
        }
        return try await getEnvelope(path: "/api/v1/wishlist", query: query)
    }

    func addToWishlist(_ track: SoulSyncSearchTrack) async throws {
        let payload = SoulSyncWishlistTrackData(track: track)
        do {
            try await postIgnoringData(
                path: "/api/v1/wishlist",
                body: SoulSyncWishlistAddRequest(
                    trackData: payload,
                    spotifyTrackData: payload,
                    failureReason: "Requested from SoulStream",
                    sourceType: "api"
                )
            )
        } catch let error as SoulSyncError where error.isAlreadyOnWishlist {
            // SoulSync used to answer 409 when the track was already queued.
            // Current servers refresh the existing row and return 200. Either
            // way the request is already on the wishlist.
            return
        }
    }

    func removeFromWishlist(id: String) async throws {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        try await delete(path: "/api/v1/wishlist/\(encoded)")
    }

    func processWishlist(trackIDs: [String]? = nil) async throws {
        try await postIgnoringData(path: "/api/v1/wishlist/process", body: SoulSyncWishlistProcessRequest(trackIds: trackIDs))
    }

    func downloads() async throws -> [SoulSyncDownloadTask] {
        let data: SoulSyncDownloadsData = try await get(path: "/api/v1/downloads")
        return data.downloads
    }

    func cancelDownload(id: String, username: String?) async throws {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        try await postIgnoringData(path: "/api/v1/downloads/\(encoded)/cancel", body: SoulSyncDownloadCancelRequest(username: username))
    }

    func watchlist() async throws -> [SoulSyncWatchlistArtist] {
        let data: SoulSyncWatchlistData = try await get(path: "/api/v1/watchlist")
        return data.artists
    }

    func addToWatchlist(artistID: String, artistName: String) async throws {
        try await postIgnoringData(
            path: "/api/v1/watchlist",
            body: SoulSyncWatchlistAddRequest(artistId: artistID, artistName: artistName)
        )
    }

    func get<T: Decodable & Sendable>(path: String, query: [URLQueryItem] = []) async throws -> T {
        let envelope: (T, SoulSyncPagination?) = try await getEnvelope(path: path, query: query)
        return envelope.0
    }

    func getEnvelope<T: Decodable & Sendable>(path: String, query: [URLQueryItem] = []) async throws -> (T, SoulSyncPagination?) {
        let request = try makeRequest(path: path, query: query, method: "GET")
        let data = try await send(request)
        return try decodeEnvelope(data)
    }

    func post<Body: Encodable, T: Decodable & Sendable>(path: String, body: Body) async throws -> T {
        var request = try makeRequest(path: path, query: [], method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let data = try await send(request)
        let decoded: (T, SoulSyncPagination?) = try decodeEnvelope(data)
        return decoded.0
    }

    func postIgnoringData<Body: Encodable>(path: String, body: Body) async throws {
        var request = try makeRequest(path: path, query: [], method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let data = try await send(request)
        try throwIfEnvelopeFailed(data)
    }

    func delete(path: String) async throws {
        let request = try makeRequest(path: path, query: [], method: "DELETE")
        let data = try await send(request)
        try throwIfEnvelopeFailed(data)
    }

    /// Web UI routes (`/api/...`, not `/api/v1`) return the payload at the top level.
    func getWeb<T: Decodable & Sendable>(path: String, query: [URLQueryItem] = []) async throws -> T {
        let request = try makeRequest(path: path, query: query, method: "GET")
        let data = try await send(request)
        try throwIfWebFailed(data)
        return try decodeWeb(data)
    }

    func postWeb<Body: Encodable>(path: String, body: Body) async throws {
        var request = try makeRequest(path: path, query: [], method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let data = try await send(request)
        try throwIfWebFailed(data)
    }

    func postWebIgnoringBody(path: String) async throws {
        try await postWeb(path: path, body: SoulSyncOptionalResponse(response: nil))
    }

    func deleteWeb(path: String, query: [URLQueryItem] = []) async throws {
        let request = try makeRequest(path: path, query: query, method: "DELETE")
        let data = try await send(request)
        try throwIfWebFailed(data)
    }

    private func decodeWeb<T: Decodable & Sendable>(_ data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw SoulSyncError.decoding(String(describing: error))
        }
    }

    private func throwIfWebFailed(_ data: Data) throws {
        guard !data.isEmpty else { return }
        if let status = try? JSONDecoder().decode(SoulSyncWebStatus.self, from: data),
           status.success == false {
            throw SoulSyncError.api(
                code: "ERROR",
                message: status.errorMessage ?? "SoulSync request failed."
            )
        }
        try throwIfEnvelopeFailed(data)
    }

    private func decodeEnvelope<T: Decodable & Sendable>(_ data: Data) throws -> (T, SoulSyncPagination?) {
        do {
            let envelope = try JSONDecoder().decode(SoulSyncEnvelope<T>.self, from: data)
            if envelope.success == false {
                throw SoulSyncError.api(
                    code: envelope.error?.code ?? "ERROR",
                    message: envelope.error?.message ?? "SoulSync request failed."
                )
            }
            guard let payload = envelope.data else {
                throw SoulSyncError.decoding("SoulSync returned an empty data payload.")
            }
            return (payload, envelope.pagination)
        } catch let error as SoulSyncError {
            throw error
        } catch {
            throw SoulSyncError.decoding(String(describing: error))
        }
    }

    private func throwIfEnvelopeFailed(_ data: Data) throws {
        guard !data.isEmpty else { return }
        if let envelope = try? JSONDecoder().decode(SoulSyncEnvelope<SoulSyncEmptyData>.self, from: data),
           envelope.success == false {
            throw SoulSyncError.api(
                code: envelope.error?.code ?? "ERROR",
                message: envelope.error?.message ?? "SoulSync request failed."
            )
        }
    }

    func makeRequest(path: String, query: [URLQueryItem], method: String) throws -> URLRequest {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { throw SoulSyncError.badURL }
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = basePath + path
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw SoulSyncError.badURL }
        var request = URLRequest(url: url, timeoutInterval: Self.requestTimeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // Header auth only. Profile keys (`spk_`) reject `?api_key=`.
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return request
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await sessionData(for: request)
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw SoulSyncError.cancelled
        } catch let error as URLError where error.code == .notConnectedToInternet || error.code == .networkConnectionLost {
            throw SoulSyncError.offline
        } catch {
            throw SoulSyncError.transport(String(describing: error))
        }

        guard let http = response as? HTTPURLResponse else { throw SoulSyncError.transport("non-HTTP response") }
        if Self.looksLikeHTML(data: data, response: http) { throw SoulSyncError.htmlResponse }
        switch http.statusCode {
        case 200...299:
            return data
        case 401, 403:
            if let message = Self.serverErrorMessage(from: data) {
                throw SoulSyncError.api(code: "HTTP_\(http.statusCode)", message: message)
            }
            throw SoulSyncError.unauthorized
        default:
            throw apiError(from: data, statusCode: http.statusCode)
        }
    }

    /// gunicorn closes the connection after every response. A reused socket can
    /// surface as `networkConnectionLost` even though Wi-Fi is up; retry once.
    private func sessionData(for request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: request)
        } catch let error as URLError where error.code == .networkConnectionLost {
            return try await session.data(for: request)
        }
    }

    private func apiError(from data: Data, statusCode: Int) -> SoulSyncError {
        if let envelope = try? JSONDecoder().decode(SoulSyncEnvelope<SoulSyncEmptyData>.self, from: data) {
            let code = envelope.error?.code ?? "HTTP_\(statusCode)"
            if let message = envelope.error?.message, !message.isEmpty {
                return .api(code: code, message: message)
            }
            if envelope.success == false {
                return .api(code: code, message: "SoulSync request failed.")
            }
        }
        if let message = Self.serverErrorMessage(from: data) {
            return .api(code: "HTTP_\(statusCode)", message: message)
        }
        if let body = try? JSONDecoder().decode(SoulSyncAPIErrorBody.self, from: data),
           let message = body.message, !message.isEmpty {
            return .api(code: body.code ?? "HTTP_\(statusCode)", message: message)
        }
        return .transport("HTTP \(statusCode)")
    }

    static func serverErrorMessage(from data: Data) -> String? {
        if let envelope = try? JSONDecoder().decode(SoulSyncEnvelope<SoulSyncEmptyData>.self, from: data),
           let message = envelope.error?.message, !message.isEmpty {
            return message
        }
        if let status = try? JSONDecoder().decode(SoulSyncWebStatus.self, from: data),
           let message = status.errorMessage, !message.isEmpty {
            return message
        }
        return nil
    }

    private static func looksLikeHTML(data: Data, response: HTTPURLResponse) -> Bool {
        if let type = response.value(forHTTPHeaderField: "Content-Type")?.lowercased(), type.contains("html") {
            return true
        }
        let whitespace: Set<UInt8> = [0x20, 0x09, 0x0A, 0x0D]
        if let first = data.first(where: { !whitespace.contains($0) }) {
            return first == UInt8(ascii: "<")
        }
        return false
    }
}

private nonisolated struct SoulSyncEmptyData: Decodable, Sendable {}
