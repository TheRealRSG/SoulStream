import Foundation
import SwiftSonic

/// Builds the mixed, personalized "Listen Now" shelf shown on Home.
nonisolated enum ListenNowFeed {
    static let previewLimit = 10

    /// Round-robins the personalized album sources so the shelf leads with a varied mix
    /// instead of the first shelf's full list. Duplicate albums keep their first position.
    static func items(
        recentlyPlayed: [AlbumID3],
        heavyRotation: [AlbumID3],
        rediscovery: [AlbumID3],
        relevantAdditions: [AlbumID3],
        limit: Int = previewLimit
    ) -> [AlbumID3] {
        guard limit > 0 else { return [] }
        let groups = [recentlyPlayed, heavyRotation, rediscovery, relevantAdditions]
        var indices = Array(repeating: 0, count: groups.count)
        var seen = Set<String>()
        var result: [AlbumID3] = []

        while result.count < limit {
            var addedInPass = false
            for groupIndex in groups.indices {
                while indices[groupIndex] < groups[groupIndex].count {
                    let album = groups[groupIndex][indices[groupIndex]]
                    indices[groupIndex] += 1
                    guard seen.insert(album.id).inserted else { continue }
                    result.append(album)
                    addedInPass = true
                    break
                }
                if result.count >= limit { break }
            }
            if !addedInPass { break }
        }
        return result
    }
}
