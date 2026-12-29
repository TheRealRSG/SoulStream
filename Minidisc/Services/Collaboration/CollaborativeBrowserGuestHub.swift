import Foundation
import OSLog
import UIKit

/// Browser guests talking to the host iPhone over the LAN or Personal Hotspot.
/// Tokens, approval, search, and queueing stay on `CollaborativeSessionService`.
@MainActor
final class CollaborativeBrowserGuestHub {
    private(set) var isRunning = false
    private(set) var port: UInt16?
    private(set) var endpoint: CollaborativeLANEndpoint?
    private(set) var availableEndpoints: [CollaborativeLANEndpoint] = []
    private(set) var statusMessage: String?

    private weak var session: CollaborativeSessionService?
    private let server = CollaborativeHTTPServer()
    private let limiter = CollaborativeGuestRateLimiter()
    private var guests: [String: BrowserGuest] = [:]
    private var knownTracks: [String: CollaborativeTrack] = [:]
    private var refreshTask: Task<Void, Never>?
    private var preferHotspot = false
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "SoulStream", category: "BrowserGuest")

    init(session: CollaborativeSessionService) {
        self.session = session
        server.onRequest = { [weak self] request, remote in
            guard let self else {
                return CollaborativeHTTPResponse.json(CollaborativeGuestErrorDTO(error: "Session ended"), status: 503)
            }
            return await self.handle(request, remoteAddress: remote)
        }
    }

    var browserJoinURL: URL? {
        guard let session, let endpoint, let port else { return nil }
        return CollaborativeBrowserJoinLink.url(
            host: endpoint.ipv4,
            port: port,
            token: session.pairingToken,
            sessionID: session.sessionID,
            peerName: session.hostDisplayName,
            pin: session.pairingPIN
        )
    }

    func start() async {
        stop(keepingGuests: false)
        preferHotspot = false
        refreshAddresses()
        do {
            let bound = try await server.start()
            port = bound
            isRunning = true
            if let endpoint {
                statusMessage = String(localized: "Guest page ready at \(endpoint.ipv4):\(bound)")
            } else {
                statusMessage = String(localized: "Guest page is running, but this iPhone has no Wi-Fi or Personal Hotspot address yet.")
            }
            startAddressRefresh()
            logger.info("Browser guest server listening on port \(bound)")
        } catch {
            isRunning = false
            port = nil
            statusMessage = String(localized: "Could not start the passenger web page on this iPhone.")
            logger.error("Guest HTTP start failed: \(error.localizedDescription, privacy: .public)")
        }
        session?.browserGuestStateDidChange()
    }

    func stop(keepingGuests: Bool = false) {
        refreshTask?.cancel()
        refreshTask = nil
        server.stop()
        isRunning = false
        port = nil
        statusMessage = nil
        if !keepingGuests {
            guests.removeAll()
            knownTracks.removeAll()
            Task { await limiter.reset() }
        }
        session?.browserGuestStateDidChange()
    }

    func setPreferHotspot(_ prefer: Bool) {
        preferHotspot = prefer
        refreshAddresses()
        session?.browserGuestStateDidChange()
    }

    func approve(guestID: String) {
        guard var guest = guests[guestID] else { return }
        guest.status = .approved
        guests[guestID] = guest
        publishGuests()
    }

    func reject(guestID: String) {
        guard var guest = guests[guestID] else { return }
        guest.status = .rejected
        guests[guestID] = guest
        publishGuests()
    }

    func remove(guestID: String) {
        guests[guestID] = nil
        publishGuests()
    }

    func ensureRunning() async {
        guard session?.role == .host, session?.transport == .multipeer else { return }
        if !isRunning {
            await start()
        } else {
            refreshAddresses()
            session?.browserGuestStateDidChange()
        }
    }

    private func startAddressRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.refreshAddresses()
                self?.session?.browserGuestStateDidChange()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func refreshAddresses() {
        let interfaces = CollaborativeLANAddressSelector.currentInterfaces()
        availableEndpoints = CollaborativeLANAddressSelector.candidates(from: interfaces)
        endpoint = CollaborativeLANAddressSelector.select(from: interfaces, preferHotspot: preferHotspot)
        if let endpoint, let port, isRunning {
            statusMessage = String(localized: "Guest page ready at \(endpoint.ipv4):\(port)")
        }
    }

    private func handle(_ request: CollaborativeHTTPRequest, remoteAddress: String?) async -> CollaborativeHTTPResponse {
        if let remoteAddress, !Self.isAllowedRemote(remoteAddress) {
            return .json(CollaborativeGuestErrorDTO(error: "Forbidden"), status: 403)
        }
        guard let session, session.role == .host, session.transport == .multipeer, isRunning else {
            return .json(CollaborativeGuestErrorDTO(error: "Session ended"), status: 503)
        }

        let token = CollaborativeGuestToken.extract(from: request)
        guard CollaborativeGuestToken.matches(token, expected: session.pairingToken) else {
            return unauthorized()
        }

        switch (request.method, request.path) {
        case ("GET", "/"), ("HEAD", "/"):
            return htmlResponse(token: session.pairingToken, request: request)
        case ("GET", "/app.css"), ("HEAD", "/app.css"):
            return assetResponse("app.css")
        case ("GET", "/app.js"), ("HEAD", "/app.js"):
            return assetResponse("app.js")
        case ("GET", "/logo.png"), ("HEAD", "/logo.png"):
            return assetResponse("logo.png")
        case ("GET", "/favicon.png"), ("HEAD", "/favicon.png"), ("GET", "/favicon.ico"), ("HEAD", "/favicon.ico"):
            return assetResponse("favicon.png")
        case ("GET", "/api/session"), ("HEAD", "/api/session"):
            return await sessionResponse(request: request)
        case ("POST", "/api/join"):
            return await join(request: request)
        case ("GET", "/api/search"):
            return await search(request: request)
        case ("POST", "/api/enqueue"):
            return await enqueue(request: request)
        case ("POST", "/api/playback"):
            return await playback(request: request)
        case ("GET", let path) where path.hasPrefix("/api/artwork/"):
            return await artwork(path: path, request: request)
        default:
            return .json(CollaborativeGuestErrorDTO(error: "Not found"), status: 404)
        }
    }

    private func htmlResponse(token: String, request: CollaborativeHTTPRequest) -> CollaborativeHTTPResponse {
        guard let data = CollaborativeGuestWebAssets.data(fileName: "index.html") else {
            return .text("Guest page missing", status: 500)
        }
        let guestID = existingGuestID(from: request) ?? UUID().uuidString.lowercased()
        return CollaborativeHTTPResponse(
            status: 200,
            reason: "OK",
            headers: ["Content-Type": "text/html; charset=utf-8"],
            body: data
        ).addingCookies(cookieValues(token: token, guestID: guestID))
    }

    private func assetResponse(_ fileName: String) -> CollaborativeHTTPResponse {
        guard let data = CollaborativeGuestWebAssets.data(fileName: fileName) else {
            return .text("Not found", status: 404)
        }
        return CollaborativeHTTPResponse(
            status: 200,
            reason: "OK",
            headers: ["Content-Type": CollaborativeGuestWebAssets.contentType(for: fileName)],
            body: data
        )
    }

    private func sessionResponse(request: CollaborativeHTTPRequest) async -> CollaborativeHTTPResponse {
        let guest = registerGuestIfNeeded(request: request, proposedName: nil)
        await session?.refreshHostSnapshot()
        return jsonSession(guest)
    }

    private func join(request: CollaborativeHTTPRequest) async -> CollaborativeHTTPResponse {
        let payload = CollaborativeGuestAPI.decodeJoin(request.body)
        let guest = registerGuestIfNeeded(request: request, proposedName: payload?.name)
        await session?.refreshHostSnapshot()
        return jsonSession(guest)
    }

    private func search(request: CollaborativeHTTPRequest) async -> CollaborativeHTTPResponse {
        let guest = registerGuestIfNeeded(request: request, proposedName: nil)
        guard guest.status == .approved else {
            return .json(CollaborativeGuestErrorDTO(error: "Waiting for the host to approve this phone."), status: 403)
        }
        guard await limiter.allowSearch(guestID: guest.id) else {
            return .json(CollaborativeGuestErrorDTO(error: "Slow down a moment before searching again."), status: 429)
        }
        let query = (request.query["q"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return .json(CollaborativeGuestSearchDTO(query: query, tracks: []))
        }
        let tracks = await session?.searchHostLibraryForGuests(query) ?? []
        for track in tracks {
            knownTracks[track.id] = track
        }
        rememberSnapshotTracks()
        let dto = CollaborativeGuestSearchDTO(query: query, tracks: tracks.map(CollaborativeGuestTrackDTO.init(track:)))
        let encoded = (try? JSONEncoder().encode(dto)) ?? Data()
        if CollaborativeGuestAPI.jsonContainsCredentialLeak(encoded) {
            return .json(CollaborativeGuestErrorDTO(error: "Search failed"), status: 500)
        }
        return .json(dto)
    }

    private func enqueue(request: CollaborativeHTTPRequest) async -> CollaborativeHTTPResponse {
        let guest = registerGuestIfNeeded(request: request, proposedName: nil)
        guard guest.status == .approved else {
            return .json(CollaborativeGuestErrorDTO(error: "Waiting for the host to approve this phone."), status: 403)
        }
        guard await limiter.allowEnqueue(guestID: guest.id) else {
            return .json(CollaborativeGuestErrorDTO(error: "Too many queue requests. Try again in a minute."), status: 429)
        }
        guard let payload = CollaborativeGuestAPI.decodeEnqueue(request.body) else {
            return .json(CollaborativeGuestErrorDTO(error: "Invalid request"), status: 400)
        }
        rememberSnapshotTracks()
        guard let track = knownTracks[payload.trackID] else {
            return .json(CollaborativeGuestErrorDTO(error: "Search for that song first."), status: 404)
        }
        await session?.enqueueFromBrowserGuest(track, playNext: payload.playNext)
        return .json(CollaborativeGuestOKDTO(ok: true))
    }

    private func playback(request: CollaborativeHTTPRequest) async -> CollaborativeHTTPResponse {
        let guest = registerGuestIfNeeded(request: request, proposedName: nil)
        guard guest.status == .approved else {
            return .json(CollaborativeGuestErrorDTO(error: "Waiting for the host to approve this phone."), status: 403)
        }
        guard session?.allowsGuestControls == true else {
            return .json(CollaborativeGuestErrorDTO(error: "The host turned off guest playback controls."), status: 403)
        }
        guard let payload = CollaborativeGuestAPI.decodePlayback(request.body),
              let command = CollaborativePlaybackCommand(rawValue: payload.command) else {
            return .json(CollaborativeGuestErrorDTO(error: "Invalid request"), status: 400)
        }
        await session?.performPlaybackFromBrowserGuest(command)
        return .json(CollaborativeGuestOKDTO(ok: true))
    }

    private func artwork(path: String, request: CollaborativeHTTPRequest) async -> CollaborativeHTTPResponse {
        let guest = registerGuestIfNeeded(request: request, proposedName: nil)
        guard guest.status == .approved else {
            return .empty(status: 403)
        }
        let rawID = String(path.dropFirst("/api/artwork/".count))
        let trackID = rawID.removingPercentEncoding ?? rawID
        rememberSnapshotTracks()
        guard let track = knownTracks[trackID] else {
            return .empty(status: 404)
        }
        guard let data = await session?.artworkJPEG(for: track) else {
            return .empty(status: 404)
        }
        return CollaborativeHTTPResponse(
            status: 200,
            reason: "OK",
            headers: ["Content-Type": "image/jpeg"],
            body: data
        )
    }

    private func registerGuestIfNeeded(request: CollaborativeHTTPRequest, proposedName: String?) -> BrowserGuest {
        let guestID = existingGuestID(from: request) ?? UUID().uuidString.lowercased()
        if var existing = guests[guestID] {
            if let proposedName {
                let trimmed = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    existing.displayName = String(trimmed.prefix(40))
                    guests[guestID] = existing
                    publishGuests()
                }
            }
            return guests[guestID] ?? existing
        }
        let autoApprove = session?.autoApproveGuests == true
        let name = sanitizedName(proposedName) ?? String(localized: "Passenger")
        let guest = BrowserGuest(
            id: guestID,
            displayName: name,
            status: autoApprove ? .approved : .pending
        )
        guests[guestID] = guest
        publishGuests()
        return guest
    }

    private func jsonSession(_ guest: BrowserGuest) -> CollaborativeHTTPResponse {
        rememberSnapshotTracks()
        let payload = CollaborativeGuestAPI.sessionPayload(
            snapshot: session?.snapshot,
            sessionID: session?.sessionID ?? "",
            hostName: session?.hostDisplayName ?? "SoulStream",
            guestID: guest.id,
            guestName: guest.displayName,
            status: guest.status.rawValue,
            message: message(for: guest)
        )
        return CollaborativeHTTPResponse.json(payload).addingCookies(
            cookieValues(token: session?.pairingToken ?? "", guestID: guest.id)
        )
    }

    private func cookieValues(token: String, guestID: String) -> [String] {
        [
            "\(CollaborativeGuestToken.cookieName)=\(token); Path=/; HttpOnly; SameSite=Lax",
            "\(CollaborativeGuestToken.guestCookieName)=\(guestID); Path=/; HttpOnly; SameSite=Lax"
        ]
    }

    private func existingGuestID(from request: CollaborativeHTTPRequest) -> String? {
        request.cookie(CollaborativeGuestToken.guestCookieName)
    }

    private func unauthorized() -> CollaborativeHTTPResponse {
        .json(CollaborativeGuestErrorDTO(error: "Scan the QR code on the host iPhone to join."), status: 401)
    }

    private func rememberSnapshotTracks() {
        guard let snapshot = session?.snapshot else { return }
        if let nowPlaying = snapshot.nowPlaying {
            knownTracks[nowPlaying.id] = nowPlaying
        }
        for track in snapshot.queue {
            knownTracks[track.id] = track
        }
    }

    private func publishGuests() {
        let pending = guests.values.filter { $0.status == .pending }.map {
            CollaborativePeer(id: $0.peerID, displayName: $0.displayName, isBrowserGuest: true)
        }
        let connected = guests.values.filter { $0.status == .approved }.map {
            CollaborativePeer(id: $0.peerID, displayName: $0.displayName, isBrowserGuest: true)
        }
        session?.replaceBrowserGuests(pending: pending, connected: connected)
    }

    private func message(for guest: BrowserGuest) -> String? {
        switch guest.status {
        case .pending: String(localized: "Waiting for the host to approve this phone.")
        case .rejected: String(localized: "The host declined this request.")
        case .approved: nil
        }
    }

    private func sanitizedName(_ name: String?) -> String? {
        guard let name else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(40))
    }

    private static func isAllowedRemote(_ address: String) -> Bool {
        if address.contains(":") {
            // Link-local and unique-local IPv6 passengers are allowed; global IPv6 is not expected on this listener.
            let lowered = address.lowercased()
            return lowered.hasPrefix("fe80:") || lowered.hasPrefix("fd") || lowered.hasPrefix("fc") || lowered == "::1"
        }
        let host = address.split(separator: "%").first.map(String.init) ?? address
        return CollaborativeLANAddressSelector.isPrivateIPv4(host) || CollaborativeLANAddressSelector.isHotspotIPv4(host)
    }
}

private struct BrowserGuest {
    enum Status: String {
        case pending
        case approved
        case rejected
    }

    var id: String
    var displayName: String
    var status: Status

    var peerID: String { "browser:\(id)" }
}
