import Foundation
import Observation
import OSLog
import SwiftSonic
import UIKit

@Observable
@MainActor
final class CollaborativeSessionService {
    private(set) var role: CollaborativeRole = .idle
    private(set) var transport: CollaborativeTransportKind = .none
    private(set) var sessionID: String = ""
    private(set) var pairingToken: String = ""
    private(set) var pairingPIN: String = ""
    private(set) var joinURL: URL?
    private(set) var qrImage: UIImage?
    private(set) var snapshot: CollaborativeSnapshot?
    private(set) var pendingGuests: [CollaborativePeer] = []
    private(set) var connectedGuests: [CollaborativePeer] = []
    private(set) var guestSearchResults: [CollaborativeTrack] = []
    private(set) var statusMessage: String?
    private(set) var isPresentingGuestExperience = false
    private(set) var browserJoinURL: URL?
    private(set) var browserServerStatus: String?
    private(set) var lanAddress: String?
    private(set) var lanInterfaceLabel: String?
    private(set) var httpPort: UInt16?
    private(set) var availableLANEndpoints: [CollaborativeLANEndpoint] = []
    private(set) var wifiQRImage: UIImage?
    var prefersHotspotAddress = false {
        didSet { browserGuests.setPreferHotspot(prefersHotspotAddress) }
    }
    var showsAppPairingQR = false {
        didSet { refreshQRCode() }
    }
    var hotspotSSID = "" {
        didSet { refreshWifiQRCode() }
    }
    var hotspotPassword = "" {
        didSet { refreshWifiQRCode() }
    }
    var autoApproveGuests: Bool {
        didSet { defaults.set(autoApproveGuests, forKey: Self.autoApproveKey) }
    }
    var allowsGuestControls: Bool {
        didSet {
            defaults.set(allowsGuestControls, forKey: Self.guestControlsKey)
            Task { await broadcastSnapshot() }
        }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private weak var container: AppContainer?
    @ObservationIgnored private let multipeer: MultipeerTransport
    @ObservationIgnored private let sharePlay = SharePlayTransport()
    @ObservationIgnored private lazy var browserGuests = CollaborativeBrowserGuestHub(session: self)
    @ObservationIgnored private var approvedTokens: Set<String> = []
    @ObservationIgnored private var multipeerPendingGuests: [CollaborativePeer] = []
    @ObservationIgnored private var multipeerConnectedGuests: [CollaborativePeer] = []
    @ObservationIgnored private var browserPendingGuests: [CollaborativePeer] = []
    @ObservationIgnored private var browserConnectedGuests: [CollaborativePeer] = []
    @ObservationIgnored private var lifecycleObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var pendingInvitations: [String: (Bool) -> Void] = [:]
    @ObservationIgnored private var searchWaiters: [String: CheckedContinuation<[CollaborativeTrack], Never>] = [:]
    @ObservationIgnored private var snapshotTask: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "SoulStream", category: "Collaboration")

    private static let autoApproveKey = "soulstream.collaboration.autoApprove"
    private static let guestControlsKey = "soulstream.collaboration.guestControls"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        autoApproveGuests = defaults.bool(forKey: Self.autoApproveKey)
        allowsGuestControls = defaults.object(forKey: Self.guestControlsKey) as? Bool ?? true
        multipeer = MultipeerTransport(displayName: UIDevice.current.name)
        bindTransports()
        sharePlay.startListening()
        observeAppLifecycle()
    }

    var hostDisplayName: String { multipeer.localDisplayName }

    /// Compact URL printed on CarPlay as a typing fallback.
    var shortBrowserURL: String? {
        guard let lanAddress, let httpPort, !pairingToken.isEmpty else { return nil }
        return "http://\(lanAddress):\(httpPort)/?t=\(pairingToken)"
    }

    /// CarPlay always prefers the browser URL so a passenger can scan the radio
    /// with any phone camera. The iPhone toggle can still show the app scheme.
    var carPlayQRPayload: String? {
        if role == .host, transport == .multipeer {
            return browserJoinURL?.absoluteString ?? shortBrowserURL ?? joinURL?.absoluteString
        }
        return joinURL?.absoluteString
    }

    func carPlayQRImage(fitting size: CGSize) -> UIImage? {
        guard let payload = carPlayQRPayload else { return nil }
        return QRCodeGenerator.image(from: payload, scale: 10, fitting: size)
    }

    func attach(container: AppContainer) {
        self.container = container
    }

    var isActive: Bool { role != .idle }

    func startLocalHostSession() {
        stopSession()
        role = .host
        transport = .multipeer
        sessionID = UUID().uuidString
        pairingToken = Self.randomToken()
        pairingPIN = Self.randomPIN()
        approvedTokens = [pairingToken]
        if !ProcessEntitlements.hasBluetoothAlwaysUsage {
            statusMessage = String(localized: "Nearby passenger sessions need Bluetooth access, which this install does not include.")
        }
        let link = CollaborativeJoinLink(
            sessionID: sessionID,
            peerName: multipeer.localDisplayName,
            token: pairingToken,
            pin: pairingPIN
        )
        joinURL = link.url
        showsAppPairingQR = false
        prefersHotspotAddress = false
        refreshQRCode()
        multipeer.startHosting(sessionID: sessionID, token: pairingToken)
        statusMessage = String(localized: "Waiting for passengers to scan the QR code.")
        startSnapshotLoop()
        Task {
            await broadcastSnapshot()
            await browserGuests.start()
        }
    }

    func startSharePlaySession() async {
        guard ProcessEntitlements.hasGroupSession else {
            statusMessage = String(localized: "SharePlay is not available in this install.")
            return
        }
        stopSession()
        role = .host
        transport = .sharePlay
        sessionID = UUID().uuidString
        pairingToken = Self.randomToken()
        pairingPIN = Self.randomPIN()
        do {
            try await sharePlay.activate(sessionID: sessionID)
            statusMessage = String(localized: "SharePlay session started.")
            startSnapshotLoop()
            await broadcastSnapshot()
        } catch {
            statusMessage = String(localized: "SharePlay could not start. Try a local passenger session instead.")
            logger.error("SharePlay activate failed: \(error.localizedDescription, privacy: .public)")
            stopSession()
        }
    }

    func stopSession() {
        snapshotTask?.cancel()
        snapshotTask = nil
        browserGuests.stop()
        multipeer.disconnect()
        sharePlay.leave()
        role = .idle
        transport = .none
        sessionID = ""
        pairingToken = ""
        pairingPIN = ""
        joinURL = nil
        qrImage = nil
        snapshot = nil
        pendingGuests = []
        connectedGuests = []
        multipeerPendingGuests = []
        multipeerConnectedGuests = []
        browserPendingGuests = []
        browserConnectedGuests = []
        guestSearchResults = []
        pendingInvitations.removeAll()
        isPresentingGuestExperience = false
        statusMessage = nil
        browserJoinURL = nil
        browserServerStatus = nil
        lanAddress = nil
        lanInterfaceLabel = nil
        httpPort = nil
        availableLANEndpoints = []
        wifiQRImage = nil
        showsAppPairingQR = false
    }

    func handleOpenURL(_ url: URL) {
        guard let link = CollaborativeJoinLink.parseAny(url) else { return }
        Task { await join(link) }
    }

    func join(_ link: CollaborativeJoinLink) async {
        stopSession()
        role = .guest
        transport = .multipeer
        sessionID = link.sessionID
        pairingToken = link.token
        pairingPIN = link.pin
        isPresentingGuestExperience = true
        statusMessage = String(localized: "Looking for the host nearby…")
        multipeer.startBrowsing()
        // Give discovery a moment, then invite any matching host.
        try? await Task.sleep(for: .milliseconds(800))
        inviteDiscoveredHost(named: link.peerName)
    }

    func approveGuest(_ peer: CollaborativePeer) {
        pendingGuests.removeAll { $0.id == peer.id }
        if peer.isBrowserGuest {
            browserGuests.approve(guestID: browserGuestID(from: peer.id))
            return
        }
        pendingInvitations[peer.id]?(true)
        pendingInvitations[peer.id] = nil
        send(.approval(accepted: true, reason: nil), to: peer.displayName)
    }

    func rejectGuest(_ peer: CollaborativePeer) {
        pendingGuests.removeAll { $0.id == peer.id }
        if peer.isBrowserGuest {
            browserGuests.reject(guestID: browserGuestID(from: peer.id))
            return
        }
        pendingInvitations[peer.id]?(false)
        pendingInvitations[peer.id] = nil
        send(.approval(accepted: false, reason: "The host declined this request."), to: peer.displayName)
    }

    func removeGuest(_ peer: CollaborativePeer) {
        if peer.isBrowserGuest {
            browserGuests.remove(guestID: browserGuestID(from: peer.id))
            return
        }
        connectedGuests.removeAll { $0.id == peer.id }
        multipeerConnectedGuests.removeAll { $0.id == peer.id }
    }

    func searchHostLibrary(_ query: String) async {
        let requestID = UUID().uuidString
        guestSearchResults = []
        send(.searchLibrary(query: query, requestID: requestID), to: nil)
        let results = await withCheckedContinuation { continuation in
            searchWaiters[requestID] = continuation
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(8))
                if let waiter = self.searchWaiters.removeValue(forKey: requestID) {
                    waiter.resume(returning: self.guestSearchResults)
                }
            }
        }
        guestSearchResults = results
    }

    func requestTrack(_ track: CollaborativeTrack, playNext: Bool) {
        if role == .host {
            Task { await enqueueOnHost(track, playNext: playNext) }
        } else {
            send(.enqueue(track: track, playNext: playNext), to: nil)
        }
    }

    func sendPlayback(_ command: CollaborativePlaybackCommand) {
        guard snapshot?.allowsGuestControls != false else { return }
        send(.playback(command), to: nil)
    }

    func dismissGuestExperience() {
        isPresentingGuestExperience = false
        if role == .guest { stopSession() }
    }

    private func bindTransports() {
        multipeer.onInvitation = { [weak self] name, respond in
            guard let self else { respond(false); return }
            if self.autoApproveGuests {
                respond(true)
            } else {
                self.pendingInvitations[name] = respond
                if !self.multipeerPendingGuests.contains(where: { $0.id == name }) {
                    self.multipeerPendingGuests.append(CollaborativePeer(id: name, displayName: name))
                    self.publishGuestLists()
                }
            }
        }
        multipeer.onFoundPeer = { [weak self] name in
            guard let self, self.role == .guest else { return }
            self.inviteDiscoveredHost(named: name)
        }
        multipeer.onPeerConnected = { [weak self] name in
            guard let self else { return }
            if self.role == .host {
                if !self.multipeerConnectedGuests.contains(where: { $0.id == name }) {
                    self.multipeerConnectedGuests.append(CollaborativePeer(id: name, displayName: name))
                }
                self.multipeerPendingGuests.removeAll { $0.id == name }
                self.publishGuestLists()
                self.statusMessage = String(localized: "\(self.connectedGuests.count) passenger(s) connected.")
                Task { await self.broadcastSnapshot() }
            } else if self.role == .guest {
                self.statusMessage = String(localized: "Connected to the host.")
                self.send(.hello(name: self.multipeer.localDisplayName, token: self.pairingToken), to: name)
            }
        }
        multipeer.onPeerDisconnected = { [weak self] name in
            self?.multipeerConnectedGuests.removeAll { $0.id == name }
            self?.publishGuestLists()
        }
        multipeer.onReceive = { [weak self] data, peer in
            self?.handleIncoming(data, from: peer)
        }
        sharePlay.onJoined = { [weak self] in
            guard let self else { return }
            if self.role == .idle {
                self.role = .guest
                self.transport = .sharePlay
                self.isPresentingGuestExperience = true
            }
            self.statusMessage = String(localized: "SharePlay connected.")
            Task { await self.broadcastSnapshot() }
        }
        sharePlay.onEnded = { [weak self] in
            self?.stopSession()
        }
        sharePlay.onReceive = { [weak self] data, peer in
            self?.handleIncoming(data, from: peer)
        }
    }

    private func inviteDiscoveredHost(named preferred: String) {
        let context = pairingToken.data(using: .utf8)
        if !preferred.isEmpty {
            multipeer.invite(peerName: preferred, context: context)
        }
    }

    private func handleIncoming(_ data: Data, from peer: String) {
        guard let message = try? CollaborativeCoding.decode(data) else { return }
        switch message {
        case .hello(let name, let token):
            guard role == .host else { return }
            if token != pairingToken && !approvedTokens.contains(token) {
                send(.approval(accepted: false, reason: "The pairing code did not match."), to: peer)
                return
            }
            if !multipeerConnectedGuests.contains(where: { $0.id == peer }) {
                multipeerConnectedGuests.append(CollaborativePeer(id: peer, displayName: name))
            }
            multipeerPendingGuests.removeAll { $0.id == peer }
            publishGuestLists()
            send(.approval(accepted: true, reason: nil), to: peer)
            Task { await broadcastSnapshot() }
        case .approval(let accepted, let reason):
            if accepted {
                statusMessage = String(localized: "The host approved this session.")
            } else {
                statusMessage = reason ?? String(localized: "The host declined this session.")
            }
        case .snapshot(let snapshot):
            self.snapshot = snapshot
        case .searchLibrary(let query, let requestID):
            guard role == .host else { return }
            Task { await replyToSearch(query: query, requestID: requestID, peer: peer) }
        case .searchResults(let requestID, let tracks):
            guestSearchResults = tracks
            if let waiter = searchWaiters.removeValue(forKey: requestID) {
                waiter.resume(returning: tracks)
            }
        case .enqueue(let track, let playNext):
            guard role == .host else { return }
            Task { await enqueueOnHost(track, playNext: playNext) }
        case .playback(let command):
            guard role == .host, allowsGuestControls else { return }
            Task { await performPlayback(command) }
        case .ping:
            break
        }
    }

    private func replyToSearch(query: String, requestID: String, peer: String) async {
        let tracks = await searchLocalLibrary(query)
        send(.searchResults(requestID: requestID, tracks: tracks), to: peer)
    }

    func searchHostLibraryForGuests(_ query: String) async -> [CollaborativeTrack] {
        await searchLocalLibrary(query)
    }

    func enqueueFromBrowserGuest(_ track: CollaborativeTrack, playNext: Bool) async {
        await enqueueOnHost(track, playNext: playNext)
    }

    func performPlaybackFromBrowserGuest(_ command: CollaborativePlaybackCommand) async {
        await performPlayback(command)
    }

    func refreshHostSnapshot() async {
        await broadcastSnapshot()
    }

    func artworkJPEG(for track: CollaborativeTrack) async -> Data? {
        guard let container else { return nil }
        if let coverArtId = track.coverArtId,
           let image = await container.artworkImageCache.load(coverArtId: coverArtId, tier: .thumb) {
            return image.jpgData(quality: 0.82)
        }
        return nil
    }

    func replaceBrowserGuests(pending: [CollaborativePeer], connected: [CollaborativePeer]) {
        browserPendingGuests = pending
        browserConnectedGuests = connected
        publishGuestLists()
        if role == .host {
            statusMessage = String(localized: "\(connectedGuests.count) passenger(s) connected.")
            Task { await broadcastSnapshot() }
        }
    }

    func browserGuestStateDidChange() {
        browserJoinURL = browserGuests.browserJoinURL
        browserServerStatus = browserGuests.statusMessage
        lanAddress = browserGuests.endpoint?.ipv4
        lanInterfaceLabel = browserGuests.endpoint?.displayLabel
        httpPort = browserGuests.port
        availableLANEndpoints = browserGuests.availableEndpoints
        refreshQRCode()
    }

    private func searchLocalLibrary(_ query: String) async -> [CollaborativeTrack] {
        guard let container else { return [] }
        var results: [CollaborativeTrack] = []
        if let search = try? await container.libraryService.search(query) {
            results.append(contentsOf: (search.song ?? []).map { CollaborativeTrack(song: DisplayableSong(from: $0)) })
        }
        let local = container.localMusic.snapshot.tracks
            .map(\.song)
            .filter {
                $0.title.localizedCaseInsensitiveContains(query)
                    || ($0.artist?.localizedCaseInsensitiveContains(query) ?? false)
                    || ($0.albumName?.localizedCaseInsensitiveContains(query) ?? false)
            }
            .prefix(25)
            .map(CollaborativeTrack.init(song:))
        results.append(contentsOf: local)
        var seen = Set<String>()
        return results.filter { seen.insert($0.id).inserted }
    }

    private func enqueueOnHost(_ track: CollaborativeTrack, playNext: Bool) async {
        guard let container else { return }
        let resolved = await resolve(track)
        if playNext {
            await container.playerService.playNext(resolved)
        } else {
            await container.playerService.addToQueue(resolved)
        }
        await broadcastSnapshot()
    }

    private func resolve(_ track: CollaborativeTrack) async -> DisplayableSong {
        if let container, let search = try? await container.libraryService.search(track.title) {
            if let match = (search.song ?? []).first(where: { $0.id == track.id })
                ?? (search.song ?? []).first(where: {
                    $0.title.compare(track.title, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
                }) {
                return DisplayableSong(from: match)
            }
        }
        if let local = container?.localMusic.snapshot.tracks.first(where: { $0.song.id == track.id })?.song {
            return local
        }
        return track.asDisplayableSong()
    }

    private func performPlayback(_ command: CollaborativePlaybackCommand) async {
        guard let player = container?.playerService else { return }
        switch command {
        case .playPause:
            await player.togglePlayPause()
        case .next:
            try? await player.skipToNext()
        case .previous:
            try? await player.skipToPrevious()
        }
        await broadcastSnapshot()
    }

    private func startSnapshotLoop() {
        snapshotTask?.cancel()
        snapshotTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.broadcastSnapshot()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func broadcastSnapshot() async {
        guard role == .host, let container else { return }
        let state = container.playerState
        let snapshot = CollaborativeSnapshot(
            sessionID: sessionID,
            hostName: multipeer.localDisplayName,
            nowPlaying: state.currentTrack.map(CollaborativeTrack.init(song:)),
            queue: state.queue.map(CollaborativeTrack.init(song:)),
            currentIndex: state.currentIndex,
            isPlaying: state.playbackState == .playing,
            allowsGuestControls: allowsGuestControls,
            guestNames: connectedGuests.map(\.displayName)
        )
        self.snapshot = snapshot
        send(.snapshot(snapshot), to: nil)
    }

    private func send(_ message: CollaborativeMessage, to peer: String?) {
        guard let data = try? CollaborativeCoding.encode(message) else { return }
        switch transport {
        case .multipeer:
            if let peer {
                multipeer.send(data, to: peer)
            } else {
                multipeer.send(data)
            }
        case .sharePlay:
            Task { await sharePlay.send(data) }
        case .none:
            break
        }
    }

    private func publishGuestLists() {
        pendingGuests = multipeerPendingGuests + browserPendingGuests
        connectedGuests = multipeerConnectedGuests + browserConnectedGuests
    }

    private func refreshQRCode() {
        if showsAppPairingQR, let joinURL {
            qrImage = QRCodeGenerator.image(from: joinURL.absoluteString)
            return
        }
        if let browserJoinURL {
            qrImage = QRCodeGenerator.image(from: browserJoinURL.absoluteString, scale: 12)
            return
        }
        if let joinURL {
            qrImage = QRCodeGenerator.image(from: joinURL.absoluteString, scale: 12)
        }
    }

    private func refreshWifiQRCode() {
        guard let payload = CollaborativeBrowserJoinLink.wifiQRPayload(ssid: hotspotSSID, password: hotspotPassword) else {
            wifiQRImage = nil
            return
        }
        wifiQRImage = QRCodeGenerator.image(from: payload)
    }

    private func browserGuestID(from peerID: String) -> String {
        if peerID.hasPrefix("browser:") {
            return String(peerID.dropFirst("browser:".count))
        }
        return peerID
    }

    private func observeAppLifecycle() {
        let center = NotificationCenter.default
        lifecycleObservers.append(center.addObserver(
            forName: UIApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.stopSession()
            }
        })
        lifecycleObservers.append(center.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.browserGuests.ensureRunning()
            }
        })
        lifecycleObservers.append(center.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.browserGuests.ensureRunning()
            }
        })
    }

    private static func randomToken() -> String {
        String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)).lowercased()
    }

    private static func randomPIN() -> String {
        String(format: "%04d", Int.random(in: 0...9999))
    }
}
