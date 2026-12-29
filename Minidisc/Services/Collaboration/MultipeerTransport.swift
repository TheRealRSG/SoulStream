import Foundation
import MultipeerConnectivity
import OSLog

/// Peer-to-peer Wi-Fi and Bluetooth transport used by the in-car QR join flow.
final class MultipeerTransport: NSObject, MCSessionDelegate, MCNearbyServiceAdvertiserDelegate, MCNearbyServiceBrowserDelegate {
    static let serviceType = "soulstream"

    var onReceive: (@MainActor (Data, String) -> Void)?
    var onPeerConnected: (@MainActor (String) -> Void)?
    var onPeerDisconnected: (@MainActor (String) -> Void)?
    var onInvitation: (@MainActor (String, @escaping (Bool) -> Void) -> Void)?
    var onFoundPeer: (@MainActor (String) -> Void)?

    private let peerID: MCPeerID
    private var session: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var discovered: [String: MCPeerID] = [:]
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "SoulStream", category: "Multipeer")

    init(displayName: String) {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        peerID = MCPeerID(displayName: trimmed.isEmpty ? "SoulStream" : String(trimmed.prefix(63)))
        super.init()
    }

    var localDisplayName: String { peerID.displayName }

    func startHosting(sessionID: String, token: String) {
        guard ProcessEntitlements.hasBluetoothAlwaysUsage else {
            logger.error("Multipeer hosting skipped: NSBluetoothAlwaysUsageDescription is missing")
            return
        }
        stop()
        let session = makeSession()
        self.session = session
        let advertiser = MCNearbyServiceAdvertiser(
            peer: peerID,
            discoveryInfo: ["session": sessionID, "token": token],
            serviceType: Self.serviceType
        )
        advertiser.delegate = self
        advertiser.startAdvertisingPeer()
        self.advertiser = advertiser
    }

    func startBrowsing() {
        guard ProcessEntitlements.hasBluetoothAlwaysUsage else {
            logger.error("Multipeer browsing skipped: NSBluetoothAlwaysUsageDescription is missing")
            return
        }
        stopBrowsing()
        if session == nil { session = makeSession() }
        let browser = MCNearbyServiceBrowser(peer: peerID, serviceType: Self.serviceType)
        browser.delegate = self
        browser.startBrowsingForPeers()
        self.browser = browser
    }

    func invite(peerName: String, context: Data?) {
        guard let session, let peer = discovered[peerName] else { return }
        browser?.invitePeer(peer, to: session, withContext: context, timeout: 20)
    }

    func send(_ data: Data) {
        guard let session, !session.connectedPeers.isEmpty else { return }
        do {
            try session.send(data, toPeers: session.connectedPeers, with: .reliable)
        } catch {
            logger.error("Multipeer send failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func send(_ data: Data, to displayName: String) {
        guard let session, let peer = session.connectedPeers.first(where: { $0.displayName == displayName }) else { return }
        do {
            try session.send(data, toPeers: [peer], with: .reliable)
        } catch {
            logger.error("Multipeer send failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func disconnect() {
        stop()
    }

    private func stop() {
        advertiser?.stopAdvertisingPeer()
        advertiser = nil
        stopBrowsing()
        session?.disconnect()
        session = nil
        discovered.removeAll()
    }

    private func stopBrowsing() {
        browser?.stopBrowsingForPeers()
        browser = nil
    }

    private func makeSession() -> MCSession {
        let session = MCSession(peer: peerID, securityIdentity: nil, encryptionPreference: .required)
        session.delegate = self
        return session
    }

    nonisolated func advertiser(
        _ advertiser: MCNearbyServiceAdvertiser,
        didReceiveInvitationFromPeer peerID: MCPeerID,
        withContext context: Data?,
        invitationHandler: @escaping (Bool, MCSession?) -> Void
    ) {
        let name = peerID.displayName
        // MultipeerConnectivity delivers invitation handlers on a background queue and they are
        // not Sendable. Host approval happens later on the main actor, so the handler is boxed
        // for that hop and invoked only after the host accepts or declines.
        let respondToInvitation = InvitationHandlerBox(invitationHandler)
        Task { @MainActor in
            self.onInvitation?(name) { accepted in
                respondToInvitation.handler(accepted, accepted ? self.session : nil)
            }
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        let name = peerID.displayName
        // MCPeerID is immutable after creation but is not Sendable. Discovery callbacks arrive
        // off the main actor, so the peer identity is boxed before hopping to store it.
        let peer = PeerIDBox(peerID: peerID)
        Task { @MainActor in
            self.discovered[name] = peer.peerID
            self.onFoundPeer?(name)
            _ = info
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        let name = peerID.displayName
        Task { @MainActor in
            self.discovered[name] = nil
        }
    }

    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        let name = peerID.displayName
        Task { @MainActor in
            switch state {
            case .connected:
                self.onPeerConnected?(name)
            case .notConnected:
                self.onPeerDisconnected?(name)
            case .connecting:
                break
            @unknown default:
                break
            }
        }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        let name = peerID.displayName
        Task { @MainActor in
            self.onReceive?(data, name)
        }
    }

    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}

    nonisolated func session(
        _ session: MCSession,
        didStartReceivingResourceWithName resourceName: String,
        fromPeer peerID: MCPeerID,
        with progress: Progress
    ) {}

    nonisolated func session(
        _ session: MCSession,
        didFinishReceivingResourceWithName resourceName: String,
        fromPeer peerID: MCPeerID,
        at localURL: URL?,
        withError error: Error?
    ) {}
}

/// Boxes a Multipeer invitation callback so it can hop to the main actor for host approval.
private nonisolated struct InvitationHandlerBox: @unchecked Sendable {
    let handler: (Bool, MCSession?) -> Void

    init(_ handler: @escaping (Bool, MCSession?) -> Void) {
        self.handler = handler
    }
}

/// Boxes an `MCPeerID` discovered off the main actor. Peer IDs do not change after creation.
private nonisolated struct PeerIDBox: @unchecked Sendable {
    let peerID: MCPeerID
}
