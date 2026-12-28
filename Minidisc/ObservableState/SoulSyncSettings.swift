import Foundation
import Observation
import OSLog

nonisolated struct SoulSyncCredentials: Codable, Sendable {
    let apiKey: String
    var headers: [String: String] = [:]
}

/// SoulSync connection: base URL in UserDefaults, API key and optional reverse-proxy headers in Keychain.
@Observable
@MainActor
final class SoulSyncSettings {
    @ObservationIgnored private let keychain: any KeychainServiceProtocol
    @ObservationIgnored private let defaults: UserDefaults

    @ObservationIgnored private var _baseURL: String
    private(set) var isConnected: Bool = false
    private(set) var connectionRevision = 0

    var baseURL: String {
        access(keyPath: \.baseURL)
        return _baseURL
    }

    private static let baseURLKey = "app.soulstream.soulsync.baseURL"
    private static let credentialsKeychainKey = "app.soulstream.soulsync.credentials"

    init(keychain: any KeychainServiceProtocol, defaults: UserDefaults = .standard) {
        self.keychain = keychain
        self.defaults = defaults
        self._baseURL = defaults.string(forKey: Self.baseURLKey) ?? ""
    }

    func loadPersistedState() async {
        let hasCreds = (try? await keychain.retrieve(SoulSyncCredentials.self, forKey: Self.credentialsKeychainKey)) != nil
        withMutation(keyPath: \.isConnected) {
            isConnected = hasCreds && !_baseURL.isEmpty
        }
        Logger.integrations.debug("SoulSync state loaded, connected=\(self.isConnected, privacy: .public)")
    }

    func currentCredentials() async -> SoulSyncCredentials? {
        try? await keychain.retrieve(SoulSyncCredentials.self, forKey: Self.credentialsKeychainKey)
    }

    func connect(baseURL: String, apiKey: String, headers: [String: String]) async throws {
        let trimmedURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        try await keychain.store(SoulSyncCredentials(apiKey: apiKey, headers: headers), forKey: Self.credentialsKeychainKey)
        defaults.set(trimmedURL, forKey: Self.baseURLKey)
        withMutation(keyPath: \.baseURL) { _baseURL = trimmedURL }
        withMutation(keyPath: \.isConnected) { isConnected = true }
        connectionRevision += 1
    }

    func disconnect() async {
        try? await keychain.delete(forKey: Self.credentialsKeychainKey)
        defaults.removeObject(forKey: Self.baseURLKey)
        withMutation(keyPath: \.baseURL) { _baseURL = "" }
        withMutation(keyPath: \.isConnected) { isConnected = false }
        connectionRevision += 1
    }

    func makeClient() async -> SoulSyncClient? {
        guard !_baseURL.isEmpty, let creds = await currentCredentials() else { return nil }
        return SoulSyncClient(urlString: _baseURL, apiKey: creds.apiKey, headers: creds.headers)
    }
}
