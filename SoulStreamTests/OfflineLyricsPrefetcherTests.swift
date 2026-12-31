import Foundation
import SwiftSonic
import SwiftData
import Testing
@testable import SoulStream

private actor LyricsPrefetchGate {
    private var opened = false
    private var waiter: CheckedContinuation<Void, Never>?
    func wait() async {
        guard !opened else { return }
        await withCheckedContinuation { waiter = $0 }
    }
    func open() {
        opened = true
        waiter?.resume()
        waiter = nil
    }
}

@Suite("Offline lyric prefetch")
struct OfflineLyricsPrefetcherTests {
    @Test @MainActor func backfillOnlyQueuesExistingFilesForTheActiveServer() async throws {
        let base = URL.temporaryDirectory.appendingPathComponent("lyric-prefetch-\(UUID())")
        defer { try? FileManager.default.removeItem(at: base) }
        let models = try ModelContainer.soulstream(inMemory: true)
        let server = MockServerService()
        let snapshot = ServerSnapshot(from: ServerConfig(displayName: "Test", baseURL: "https://example.invalid", username: "test"))
        server.connection = try ServerConnection(version: .init(serverID: snapshot.id, revision: 1), server: snapshot,
                                                 credentials: .init(password: "test", customHeaders: [:]))
        let directory = base.appendingPathComponent("downloads/\(snapshot.id.uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data([1]).write(to: directory.appendingPathComponent("present.mp3"))
        for id in ["present", "missing"] {
            models.mainContext.insert(DownloadedTrack(songId: id, serverId: snapshot.id,
                filePath: "\(snapshot.id.uuidString)/\(id).mp3", fileSize: 1, mimeType: "audio/mpeg",
                title: id, artist: "Artist"))
        }
        try models.mainContext.save()
        let (events, continuation) = AsyncStream<String>.makeStream()
        let prefetcher = OfflineLyricsPrefetcher { song, _, _ in
            continuation.yield(song.id)
            if song.id == "sentinel" { continuation.finish() }
        }
        let downloads = DownloadService(serverService: server, modelContainer: models, toastService: ToastService(),
                                        baseDirectory: base, lyricsPrefetcher: prefetcher)
        await downloads.prefetchLyricsForExistingDownloads()
        await prefetcher.enqueue(Song(id: "sentinel", title: "Sentinel"), serverID: snapshot.id)
        var iterator = events.makeAsyncIterator()
        let first = await iterator.next()
        let second = await iterator.next()
        #expect(first == "present")
        #expect(second == "sentinel")
        continuation.finish()
    }

    @Test func cancellingBackfillKeepsExplicitDownloads() async {
        let gate = LyricsPrefetchGate()
        let (events, continuation) = AsyncStream<String>.makeStream()
        let prefetcher = OfflineLyricsPrefetcher { song, _, _ in
            continuation.yield(song.id)
            if song.id == "active" { await gate.wait() }
        }
        let server = UUID()
        await prefetcher.enqueue(Song(id: "active", title: "Active"), serverID: server)
        var iterator = events.makeAsyncIterator()
        let first = await iterator.next()
        #expect(first == "active")
        await prefetcher.enqueue(Song(id: "backfill", title: "Backfill"), serverID: server, requiresUnmetered: true)
        await prefetcher.enqueue(Song(id: "explicit", title: "Explicit"), serverID: server)
        await prefetcher.cancelBackfill()
        await gate.open()
        let second = await iterator.next()
        #expect(second == "explicit")
        continuation.finish()
    }

    @Test func explicitDownloadUpgradesAnInFlightBackfill() async {
        let gate = LyricsPrefetchGate()
        let (events, continuation) = AsyncStream<Bool>.makeStream()
        let prefetcher = OfflineLyricsPrefetcher { _, _, requiresUnmetered in
            continuation.yield(requiresUnmetered)
            if requiresUnmetered { await gate.wait() }
        }
        let server = UUID()
        let song = Song(id: "one", title: "First")
        await prefetcher.enqueue(song, serverID: server, requiresUnmetered: true)
        var iterator = events.makeAsyncIterator()
        let first = await iterator.next()
        #expect(first == true)
        await prefetcher.enqueue(song, serverID: server)
        await gate.open()
        let upgraded = await iterator.next()
        #expect(upgraded == false)
        continuation.finish()
    }

    @Test func serializesAndDeduplicatesPendingSongs() async {
        let gate = LyricsPrefetchGate()
        let (events, continuation) = AsyncStream<String>.makeStream()
        let prefetcher = OfflineLyricsPrefetcher { song, _, _ in
            continuation.yield(song.id)
            if song.id == "one" { await gate.wait() }
        }
        let server = UUID()
        let one = Song(id: "one", title: "First")
        await prefetcher.enqueue(one, serverID: server)
        var iterator = events.makeAsyncIterator()
        let first = await iterator.next()
        #expect(first == "one")
        await prefetcher.enqueue(one, serverID: server)
        await prefetcher.enqueue(Song(id: "two", title: "Second"), serverID: server)
        await gate.open()
        let second = await iterator.next()
        #expect(second == "two")
        continuation.finish()
    }
}
