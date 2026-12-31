import Foundation
import SwiftSonic

/// Serializes best-effort lyric lookups so downloading an album cannot flood providers.
actor OfflineLyricsPrefetcher {
    typealias Fetch = @Sendable (Song, UUID, Bool) async -> Void
    private struct Key: Hashable { let songID: String; let serverID: UUID }
    private struct Request { let song: Song; let key: Key; var requiresUnmetered: Bool }
    private let fetch: Fetch
    private var queue: [Request] = []
    private var pending: Set<Key> = []
    private var active: Request?
    private var upgrades: Set<Key> = []
    private var worker: Task<Void, Never>?

    init(fetch: @escaping Fetch) { self.fetch = fetch }

    func enqueue(_ song: Song, serverID: UUID, requiresUnmetered: Bool = false) {
        let key = Key(songID: song.id, serverID: serverID)
        guard pending.insert(key).inserted else {
            if !requiresUnmetered, let index = queue.firstIndex(where: { $0.key == key }) {
                queue[index].requiresUnmetered = false
            } else if !requiresUnmetered, active?.key == key, active?.requiresUnmetered == true {
                upgrades.insert(key)
            }
            return
        }
        queue.append(Request(song: song, key: key, requiresUnmetered: requiresUnmetered))
        guard worker == nil else { return }
        worker = Task { await drain() }
    }

    func cancelBackfill() {
        let cancelled = queue.filter(\.requiresUnmetered)
        queue.removeAll(where: \.requiresUnmetered)
        for request in cancelled { pending.remove(request.key) }
    }

    private func drain() async {
        while !queue.isEmpty && !Task.isCancelled {
            let request = queue.removeFirst()
            active = request
            await fetch(request.song, request.key.serverID, request.requiresUnmetered)
            active = nil
            if upgrades.remove(request.key) != nil {
                queue.append(Request(song: request.song, key: request.key, requiresUnmetered: false))
            } else {
                pending.remove(request.key)
            }
        }
        worker = nil
    }
}
