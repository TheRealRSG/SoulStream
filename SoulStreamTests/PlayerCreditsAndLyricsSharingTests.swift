import Foundation
import SwiftSonic
import Testing
@testable import SoulStream

@Suite("Player credits and lyrics sharing")
struct PlayerCreditsAndLyricsSharingTests {
    @Test func preservesContributorCreditsAcrossQueueEncoding() throws {
        let song = Song(
            id: "song", title: "Title",
            contributors: [Contributor(role: "producer", subRole: "mix", artist: ContributorArtist(id: "a", name: " Artist "))],
            displayComposer: "Composer"
        )
        let track = DisplayableSong(from: song)
        #expect(track.credits == [
            TrackCredit(name: "Artist", role: "producer", subRole: "mix"),
            TrackCredit(name: "Composer", role: "composer", subRole: nil)
        ])
        let decoded = try JSONDecoder().decode(DisplayableSong.self, from: JSONEncoder().encode(track))
        #expect(decoded.credits == track.credits)
    }

    @Test func ignoresEmptyCreditsAndDoesNotDuplicateComposer() {
        let artist = ContributorArtist(id: "a", name: "Composer")
        let song = Song(id: "song", title: "Title", contributors: [
            Contributor(role: "composer", artist: artist),
            Contributor(role: " ", artist: artist),
            Contributor(role: "producer", artist: ContributorArtist(id: "b", name: " "))
        ], displayComposer: "Composer")
        #expect(DisplayableSong(from: song).credits == [TrackCredit(name: "Composer", role: "composer", subRole: nil)])
        #expect(DisplayableSong(from: Song(id: "none", title: "Title", displayComposer: " ")).credits == nil)
    }

    @Test func decodesOlderQueueWithoutCredits() throws {
        let track = DisplayableSong(from: Song(id: "song", title: "Title"))
        let data = try JSONEncoder().encode(track)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "credits")
        let decoded = try JSONDecoder().decode(DisplayableSong.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded.credits == nil)
    }

    @Test func sharesReadableLyricsWithoutTimingTags() {
        let lyrics = StructuredLyrics(synced: true, line: [
            Line(value: "<00:01.00>Hello <00:01.50>world", start: 1000),
            Line(value: ""),
            Line(value: "Next line", start: 3000)
        ])
        #expect(LyricsService.shareText(for: lyrics) == "Hello world\n\nNext line")
        #expect(LyricsService.shareText(for: StructuredLyrics(synced: false, line: [Line(value: " ")])) == nil)
    }
}
