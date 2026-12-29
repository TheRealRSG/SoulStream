import Foundation

/// Incremental HTTP/1.1 request parser for the in-process passenger server.
/// The host only speaks plain HTTP on the LAN; this type never opens sockets.
nonisolated enum CollaborativeHTTPParser {
    static let maxHeaderBytes = 16_384
    static let maxBodyBytes = 16_384

    static func parse(_ buffer: Data) -> CollaborativeHTTPParseResult {
        guard let headerEnd = indexOfHeaderTerminator(in: buffer) else {
            if buffer.count > maxHeaderBytes { return .invalid }
            return .incomplete
        }
        let headerByteCount = headerEnd + 4
        if headerByteCount > maxHeaderBytes { return .invalid }
        guard let headerText = String(data: buffer.prefix(headerEnd), encoding: .utf8) else {
            return .invalid
        }
        let lines = headerText.split(separator: "\r\n", omittingEmptySubsequences: false)
        guard let requestLine = lines.first else { return .invalid }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else { return .invalid }
        let method = String(parts[0]).uppercased()
        let rawTarget = String(parts[1])
        guard method == "GET" || method == "POST" || method == "HEAD" else { return .invalid }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if line.isEmpty { continue }
            guard let colon = line.firstIndex(of: ":") else { return .invalid }
            let name = line[..<colon].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return .invalid }
            headers[name] = value
        }

        let contentLength: Int
        if let rawLength = headers["content-length"] {
            guard let parsed = Int(rawLength), parsed >= 0 else { return .invalid }
            if parsed > maxBodyBytes { return .invalid }
            contentLength = parsed
        } else {
            contentLength = 0
        }

        let total = headerByteCount + contentLength
        if buffer.count < total { return .incomplete }
        let body = contentLength == 0 ? Data() : buffer.subdata(in: headerByteCount..<total)
        let target = splitTarget(rawTarget)
        return .request(
            CollaborativeHTTPRequest(
                method: method,
                path: target.path,
                query: target.query,
                headers: headers,
                body: body
            ),
            consumed: total
        )
    }

    static func cookieValue(named name: String, in header: String?) -> String? {
        guard let header, !header.isEmpty else { return nil }
        for part in header.split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1).map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard pair.count == 2, pair[0] == name else { continue }
            return pair[1].removingPercentEncoding ?? pair[1]
        }
        return nil
    }

    static func queryItems(from rawQuery: String) -> [String: String] {
        var items: [String: String] = [:]
        for pair in rawQuery.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1)
            guard let rawName = parts.first else { continue }
            let name = String(rawName).removingPercentEncoding ?? String(rawName)
            let rawValue = parts.count == 2 ? String(parts[1]) : ""
            let value = rawValue.removingPercentEncoding ?? rawValue
            if items[name] == nil {
                items[name] = value
            }
        }
        return items
    }

    private static func splitTarget(_ rawTarget: String) -> (path: String, query: [String: String]) {
        let trimmed = rawTarget.split(separator: "#", maxSplits: 1).first.map(String.init) ?? rawTarget
        guard let mark = trimmed.firstIndex(of: "?") else {
            return (normalizePath(trimmed), [:])
        }
        let path = String(trimmed[..<mark])
        let query = String(trimmed[trimmed.index(after: mark)...])
        return (normalizePath(path), queryItems(from: query))
    }

    private static func normalizePath(_ path: String) -> String {
        let decoded = path.removingPercentEncoding ?? path
        if decoded.isEmpty { return "/" }
        return decoded
    }

    private static func indexOfHeaderTerminator(in buffer: Data) -> Int? {
        let terminator = Data([0x0D, 0x0A, 0x0D, 0x0A])
        guard buffer.count >= 4 else { return nil }
        return buffer.range(of: terminator)?.lowerBound
    }
}

nonisolated enum CollaborativeHTTPParseResult: Sendable, Equatable {
    case incomplete
    case invalid
    case request(CollaborativeHTTPRequest, consumed: Int)
}

nonisolated struct CollaborativeHTTPRequest: Sendable, Equatable {
    var method: String
    var path: String
    var query: [String: String]
    var headers: [String: String]
    var body: Data

    func header(_ name: String) -> String? {
        headers[name.lowercased()]
    }

    func cookie(_ name: String) -> String? {
        CollaborativeHTTPParser.cookieValue(named: name, in: header("cookie"))
    }
}

nonisolated struct CollaborativeHTTPResponse: Sendable, Equatable {
    var status: Int
    var reason: String
    var headers: [String: String]
    var extraHeaderLines: [String]
    var body: Data

    init(
        status: Int,
        reason: String,
        headers: [String: String],
        extraHeaderLines: [String] = [],
        body: Data
    ) {
        self.status = status
        self.reason = reason
        self.headers = headers
        self.extraHeaderLines = extraHeaderLines
        self.body = body
    }

    static func json(_ value: some Encodable, status: Int = 200, extraHeaders: [String: String] = [:]) -> CollaborativeHTTPResponse {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let body = (try? encoder.encode(value)) ?? Data("{}".utf8)
        var headers = extraHeaders
        headers["Content-Type"] = "application/json; charset=utf-8"
        return CollaborativeHTTPResponse(status: status, reason: reasonPhrase(status), headers: headers, body: body)
    }

    static func text(_ string: String, status: Int = 200, contentType: String = "text/plain; charset=utf-8") -> CollaborativeHTTPResponse {
        CollaborativeHTTPResponse(
            status: status,
            reason: reasonPhrase(status),
            headers: ["Content-Type": contentType],
            body: Data(string.utf8)
        )
    }

    static func empty(status: Int, extraHeaders: [String: String] = [:]) -> CollaborativeHTTPResponse {
        CollaborativeHTTPResponse(status: status, reason: reasonPhrase(status), headers: extraHeaders, body: Data())
    }

    func addingCookies(_ cookies: [String]) -> CollaborativeHTTPResponse {
        var copy = self
        copy.extraHeaderLines.append(contentsOf: cookies.map { "Set-Cookie: \($0)" })
        return copy
    }

    func serialized(includeBody: Bool = true) -> Data {
        var headerLines = [
            "HTTP/1.1 \(status) \(reason)",
            "Connection: close",
            "Cache-Control: no-store",
            "X-Content-Type-Options: nosniff",
            "Referrer-Policy: no-referrer",
            "Content-Security-Policy: default-src 'self'; img-src 'self' data:; style-src 'self'; script-src 'self'"
        ]
        var merged = headers
        merged["Content-Length"] = String(body.count)
        for key in merged.keys.sorted() {
            headerLines.append("\(key): \(merged[key] ?? "")")
        }
        headerLines.append(contentsOf: extraHeaderLines)
        var data = Data((headerLines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        if includeBody {
            data.append(body)
        }
        return data
    }

    static func reasonPhrase(_ status: Int) -> String {
        switch status {
        case 200: "OK"
        case 204: "No Content"
        case 400: "Bad Request"
        case 401: "Unauthorized"
        case 403: "Forbidden"
        case 404: "Not Found"
        case 405: "Method Not Allowed"
        case 409: "Conflict"
        case 413: "Payload Too Large"
        case 429: "Too Many Requests"
        case 500: "Internal Server Error"
        case 503: "Service Unavailable"
        default: "OK"
        }
    }
}

nonisolated enum CollaborativeGuestToken {
    static let queryName = "t"
    static let cookieName = "soulstream_t"
    static let guestCookieName = "soulstream_guest"

    /// Constant-time equality so a LAN attacker cannot learn the token byte by byte.
    static func matches(_ provided: String?, expected: String) -> Bool {
        guard let provided, !expected.isEmpty else { return false }
        let left = Array(provided.utf8)
        let right = Array(expected.utf8)
        guard left.count == right.count else { return false }
        var difference: UInt8 = 0
        for index in 0..<left.count {
            difference |= left[index] ^ right[index]
        }
        return difference == 0
    }

    static func extract(from request: CollaborativeHTTPRequest) -> String? {
        if let query = request.query[queryName], !query.isEmpty { return query }
        if let header = request.header("x-soulstream-token"), !header.isEmpty { return header }
        if let cookie = request.cookie(cookieName), !cookie.isEmpty { return cookie }
        return nil
    }
}
