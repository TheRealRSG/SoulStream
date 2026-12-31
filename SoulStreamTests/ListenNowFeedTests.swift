import Foundation
import SwiftSonic
import Testing
@testable import SoulStream

struct ListenNowFeedTests {
    private func album(_ id: String) -> AlbumID3 {
        AlbumID3(id: id, name: "Album \(id)", songCount: 1, duration: 100)
    }

    @Test func interleavesSourcesAndKeepsFirstOccurrence() {
        let items = ListenNowFeed.items(
            recentlyPlayed: [album("recent-1"), album("shared")],
            heavyRotation: [album("shared"), album("heavy-1")],
            rediscovery: [album("rediscover-1")],
            relevantAdditions: [album("addition-1")],
            limit: 10
        )
        #expect(items.map(\.id) == [
            "recent-1", "shared", "rediscover-1", "addition-1", "heavy-1"
        ])
    }

    @Test func defaultPreviewLimitCapsLongSources() {
        let recent = (0..<12).map { album("r\($0)") }
        let items = ListenNowFeed.items(
            recentlyPlayed: recent,
            heavyRotation: [album("h1"), album("h2")],
            rediscovery: [],
            relevantAdditions: []
        )
        #expect(items.count == ListenNowFeed.previewLimit)
        #expect(items.map(\.id) == ["r0", "h1", "r1", "h2", "r2", "r3", "r4", "r5", "r6", "r7"])
    }

    @Test func respectsLimitAndEmptySources() {
        #expect(ListenNowFeed.items(
            recentlyPlayed: [], heavyRotation: [], rediscovery: [], relevantAdditions: []
        ).isEmpty)
        #expect(ListenNowFeed.items(
            recentlyPlayed: [album("a"), album("b")],
            heavyRotation: [album("c"), album("d")],
            rediscovery: [],
            relevantAdditions: [],
            limit: 3
        ).map(\.id) == ["a", "c", "b"])
        #expect(ListenNowFeed.items(
            recentlyPlayed: [album("a")],
            heavyRotation: [], rediscovery: [], relevantAdditions: [], limit: 0
        ).isEmpty)
    }
}
