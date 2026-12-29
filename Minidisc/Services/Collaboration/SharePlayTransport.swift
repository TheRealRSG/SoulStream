import Foundation
import GroupActivities
import OSLog

nonisolated struct SoulStreamListenTogether: GroupActivity, Codable, Sendable {
    var sessionID: String

    static let activityIdentifier = "soulstream.listen-together"

    var metadata: GroupActivityMetadata {
        var metadata = GroupActivityMetadata()
        metadata.title = "SoulStream Listen Together"
        metadata.subtitle = "Queue music with friends"
        metadata.type = .listenTogether
        return metadata
    }
}

@MainActor
final class SharePlayTransport {
    var onReceive: ((Data, String) -> Void)?
    var onJoined: (() -> Void)?
    var onEnded: (() -> Void)?

    private var session: GroupSession<SoulStreamListenTogether>?
    private var messenger: GroupSessionMessenger?
    private var tasks: [Task<Void, Never>] = []
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "SoulStream", category: "SharePlay")

    func startListening() {
        guard ProcessEntitlements.hasGroupSession else {
            logger.info("SharePlay skipped: this install is missing the Group Activities entitlement")
            return
        }
        tasks.append(Task { [weak self] in
            for await session in SoulStreamListenTogether.sessions() {
                guard let self, !Task.isCancelled else { return }
                self.configure(session)
            }
        })
    }

    func activate(sessionID: String) async throws {
        guard ProcessEntitlements.hasGroupSession else {
            throw CollaborativeSessionError.sharePlayUnavailable
        }
        let activity = SoulStreamListenTogether(sessionID: sessionID)
        switch await activity.prepareForActivation() {
        case .activationPreferred:
            _ = try await activity.activate()
        case .activationDisabled:
            throw CollaborativeSessionError.sharePlayUnavailable
        case .cancelled:
            throw CollaborativeSessionError.cancelled
        @unknown default:
            _ = try await activity.activate()
        }
    }

    func send(_ data: Data) async {
        guard let messenger else { return }
        do {
            try await messenger.send(data)
        } catch {
            logger.error("SharePlay send failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func leave() {
        session?.leave()
        reset()
    }

    private func configure(_ session: GroupSession<SoulStreamListenTogether>) {
        reset()
        self.session = session
        let messenger = GroupSessionMessenger(session: session)
        self.messenger = messenger
        session.join()
        onJoined?()

        tasks.append(Task { [weak self] in
            for await (data, context) in messenger.messages(of: Data.self) {
                guard let self, !Task.isCancelled else { return }
                self.onReceive?(data, String(describing: context.source.id))
            }
        })

        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                if case .invalidated = session.state {
                    self?.onEnded?()
                    self?.reset()
                    return
                }
                try? await Task.sleep(for: .seconds(1))
            }
        })
    }

    private func reset() {
        tasks.forEach { $0.cancel() }
        tasks.removeAll()
        messenger = nil
        session = nil
    }
}

nonisolated enum CollaborativeSessionError: Error, Sendable {
    case sharePlayUnavailable
    case cancelled
    case notHosting
    case notConnected
}
