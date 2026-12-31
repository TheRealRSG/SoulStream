import Foundation
import SwiftSonic
import Testing
@testable import SoulStream

@Suite("Additional lyric languages")
struct LyricsCompanionTests {
    @Test func matchesTimedLinesWithoutGuessingUnalignedLines() {
        let primary = StructuredLyrics(lang: "en", synced: true, line: [
            Line(value: "First", start: 1000), Line(value: "Second", start: 2000), Line(value: "Third", start: 4000)
        ], offset: 100)
        let companion = StructuredLyrics(lang: "fr", synced: true, line: [
            Line(value: "Un", start: 1100), Line(value: "Deux", start: 2150), Line(value: "Unmatched", start: 5000)
        ])
        #expect(LyricsCompanion.aligned(primary: primary, companion: companion) == ["Un", "Deux", nil])
    }

    @Test func plainLanguagesOnlyAlignWithMatchingLineCounts() {
        let primary = StructuredLyrics(lang: "en", synced: false, line: [Line(value: "One"), Line(value: "Two")])
        let matched = StructuredLyrics(lang: "fr", synced: false, line: [Line(value: "Un"), Line(value: "Deux")])
        let incomplete = StructuredLyrics(lang: "fr", synced: false, line: [Line(value: "Un")])
        #expect(LyricsCompanion.aligned(primary: primary, companion: matched) == ["Un", "Deux"])
        #expect(LyricsCompanion.aligned(primary: primary, companion: incomplete) == [nil, nil])
    }

    @Test func romanizationDoesNotReplaceTheOriginal() {
        #expect(LyricsCompanion.romanization("hello") == nil)
        let converted = LyricsCompanion.romanization("東京")
        #expect(converted != nil)
        #expect(converted != "東京")
    }
}
