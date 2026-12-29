import Foundation
import Network
import OSLog

/// Minimal LAN HTTP/1.1 server built on Network.framework.
///
/// Background behaviour, documented honestly:
/// iOS keeps this process alive while SoulStream is playing audio, which is the
/// CarPlay case. The listener is started on a background queue and is not torn
/// down when the scene backgrounds. If playback stops and iOS suspends the app,
/// incoming passenger requests pause until the host returns to the foreground
/// or starts playback again. Force-quitting SoulStream always stops the server.
/// A silent-audio keep-alive is intentionally not used.
nonisolated final class CollaborativeHTTPServer: @unchecked Sendable {
    static let preferredPort: UInt16 = 8741
    static let fallbackPorts: [UInt16] = [8741, 8742, 8743, 8744, 8745, 8750, 8787]

    private let queue = DispatchQueue(label: "app.soulstream.guest-http", qos: .userInitiated)
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "SoulStream", category: "GuestHTTP")
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var buffers: [ObjectIdentifier: Data] = [:]
    var onRequest: (@MainActor (CollaborativeHTTPRequest, String?) async -> CollaborativeHTTPResponse)?
    var onStateChange: (@MainActor (String) -> Void)?

    private(set) var boundPort: UInt16?

    func start() async throws -> UInt16 {
        stop()
        var lastError: Error = CollaborativeHTTPServerError.noPortAvailable
        for port in Self.fallbackPorts {
            do {
                let bound = try await start(on: port)
                boundPort = bound
                return bound
            } catch {
                lastError = error
                stop()
                logger.info("Guest HTTP port \(port) unavailable: \(error.localizedDescription, privacy: .public)")
            }
        }
        do {
            let bound = try await start(on: nil)
            boundPort = bound
            return bound
        } catch {
            throw lastError
        }
    }

    func stop() {
        queue.sync {
            for connection in connections.values {
                connection.cancel()
            }
            connections.removeAll()
            buffers.removeAll()
            listener?.cancel()
            listener = nil
            boundPort = nil
        }
    }

    private func start(on port: UInt16?) async throws -> UInt16 {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let parameters = NWParameters.tcp
                    parameters.allowLocalEndpointReuse = true
                    parameters.includePeerToPeer = false
                    let listener: NWListener
                    if let port, let nwPort = NWEndpoint.Port(rawValue: port) {
                        listener = try NWListener(using: parameters, on: nwPort)
                    } else {
                        listener = try NWListener(using: parameters)
                    }
                    let resume = ResumeOnce(continuation)
                    listener.stateUpdateHandler = { [weak self] state in
                        guard let self else { return }
                        switch state {
                        case .ready:
                            let resolved = listener.port?.rawValue ?? port ?? 0
                            self.boundPort = resolved
                            Task { @MainActor in self.onStateChange?("ready") }
                            resume.succeed(resolved)
                        case .failed(let error):
                            Task { @MainActor in self.onStateChange?("failed") }
                            listener.cancel()
                            resume.fail(error)
                        case .cancelled:
                            Task { @MainActor in self.onStateChange?("stopped") }
                        default:
                            break
                        }
                    }
                    listener.newConnectionHandler = { [weak self] connection in
                        self?.accept(connection)
                    }
                    self.listener = listener
                    listener.start(queue: self.queue)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func accept(_ connection: NWConnection) {
        let id = ObjectIdentifier(connection)
        connections[id] = connection
        buffers[id] = Data()
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.drop(connection)
            default:
                break
            }
        }
        connection.start(queue: queue)
        receive(on: connection)
    }

    private func receive(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8_192) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            let id = ObjectIdentifier(connection)
            if let data, !data.isEmpty {
                self.buffers[id, default: Data()].append(data)
            }
            if let buffer = self.buffers[id] {
                switch CollaborativeHTTPParser.parse(buffer) {
                case .incomplete:
                    if isComplete || error != nil {
                        self.drop(connection)
                    } else if buffer.count > CollaborativeHTTPParser.maxHeaderBytes + CollaborativeHTTPParser.maxBodyBytes {
                        self.reply(.text("Payload too large", status: 413), on: connection)
                    } else {
                        self.receive(on: connection)
                    }
                case .invalid:
                    self.reply(.text("Bad request", status: 400), on: connection)
                case .request(let request, _):
                    let remote = Self.remoteAddress(of: connection)
                    let connectionID = ObjectIdentifier(connection)
                    let headOnly = request.method == "HEAD"
                    Task { @MainActor in
                        let response: CollaborativeHTTPResponse
                        if let handler = self.onRequest {
                            response = await handler(request, remote)
                        } else {
                            response = .text("Unavailable", status: 503)
                        }
                        self.queue.async {
                            guard let live = self.connections[connectionID] else { return }
                            self.reply(response, on: live, headOnly: headOnly)
                        }
                    }
                }
            } else if isComplete || error != nil {
                self.drop(connection)
            }
        }
    }

    private func reply(_ response: CollaborativeHTTPResponse, on connection: NWConnection, headOnly: Bool = false) {
        let payload = response.serialized(includeBody: !headOnly)
        connection.send(content: payload, completion: .contentProcessed { [weak self] _ in
            connection.cancel()
            self?.drop(connection)
        })
    }

    private func drop(_ connection: NWConnection) {
        let id = ObjectIdentifier(connection)
        connections[id] = nil
        buffers[id] = nil
    }

    private static func remoteAddress(of connection: NWConnection) -> String? {
        switch connection.endpoint {
        case .hostPort(let host, _):
            switch host {
            case .ipv4(let address):
                return "\(address)"
            case .ipv6(let address):
                return "\(address)"
            case .name(let name, _):
                return name
            @unknown default:
                return nil
            }
        default:
            return nil
        }
    }
}

nonisolated enum CollaborativeHTTPServerError: Error, Sendable {
    case noPortAvailable
}

/// NWListener can report `.ready` and `.failed` from its queue; the checked
/// continuation must resume only once.
private nonisolated final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<UInt16, Error>?

    init(_ continuation: CheckedContinuation<UInt16, Error>) {
        self.continuation = continuation
    }

    func succeed(_ port: UInt16) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: port)
    }

    func fail(_ error: Error) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(throwing: error)
    }
}
