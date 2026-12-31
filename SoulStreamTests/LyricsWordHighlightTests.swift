import Foundation
import SwiftSonic
import Testing
@testable import SoulStream

@Suite("LyricsWordHighlight")
struct LyricsWordHighlightTests {
    @Test func explicitVocalMarkersKeepTimingAndAreHiddenFromDisplay() {
        let lyrics = StructuredLyrics(synced: true, line: [
            Line(value: "<00:01.00>[background] Echo <00:01.50>again", start: 1000),
            Line(value: "[duet] Response", start: 2000),
            Line(value: "[verse] Literal text", start: 3000)
        ])
        let lines = LyricsWordHighlight.displayLines(for: lyrics)
        #expect(lines[0].voice == .background)
        #expect(lines[0].text == "Echo again")
        #expect(lines[0].words.map(\.startMilliseconds) == [1000, 1500])
        #expect(lines[1].voice == .duet)
        #expect(lines[1].text == "Response")
        #expect(lines[2].voice == nil)
        #expect(lines[2].text == "[verse] Literal text")
    }
    @Test func parsesEnhancedWordTagsAndStripsThemFromDisplayText() throws {
        let parsed = try #require(
            LyricsWordHighlight.enhancedLine(
                from: "<00:01.00>Hello <00:01.40>cruel <00:01.90>world"
            )
        )
        #expect(parsed.text == "Hello cruel world")
        #expect(parsed.words.map(\.text) == ["Hello ", "cruel ", "world"])
        #expect(parsed.words.map(\.startMilliseconds) == [1_000, 1_400, 1_900])
        #expect(LyricsWordHighlight.enhancedLine(from: "Plain line") == nil)
    }

    @Test func activeWordIndexTracksElapsedTime() {
        let words = [
            TimedLyricWord(text: "Hello ", startMilliseconds: 1_000),
            TimedLyricWord(text: "cruel ", startMilliseconds: 1_400),
            TimedLyricWord(text: "world", startMilliseconds: 1_900),
        ]
        #expect(LyricsWordHighlight.activeWordIndex(in: words, elapsedMilliseconds: 999) == nil)
        #expect(LyricsWordHighlight.activeWordIndex(in: words, elapsedMilliseconds: 1_000) == 0)
        #expect(LyricsWordHighlight.activeWordIndex(in: words, elapsedMilliseconds: 1_399) == 0)
        #expect(LyricsWordHighlight.activeWordIndex(in: words, elapsedMilliseconds: 1_400) == 1)
        #expect(LyricsWordHighlight.activeWordIndex(in: words, elapsedMilliseconds: 4_000) == 2)
    }

    @Test func enhancedLyricsUseExplicitWordTimingsAndStripTagsForDisplay() {
        let structured = StructuredLyrics(
            lang: "en",
            synced: true,
            line: [
                Line(value: "<00:01.00>Run <00:01.50>boy <00:02.00>run", start: 1_000),
                Line(value: "Plain next line", start: 3_000),
            ]
        )
        let lines = LyricsWordHighlight.displayLines(for: structured)

        #expect(lines[0].text == "Run boy run")
        #expect(lines[0].words.map(\.startMilliseconds) == [1_000, 1_500, 2_000])
        #expect(lines[1].text == "Plain next line")
        #expect(lines[1].words.count == 3)
    }

    @Test func lineOnlySyncedLyricsPaceWordsInsideTheLine() {
        let structured = StructuredLyrics(
            lang: "en",
            synced: true,
            line: [
                Line(value: "one two three four", start: 1_000),
                Line(value: "next", start: 3_000),
            ]
        )
        let words = LyricsWordHighlight.displayLines(for: structured)[0].words
        #expect(words.map(\.text) == ["one ", "two ", "three ", "four"])
        #expect(words.map(\.startMilliseconds) == [1_000, 1_420, 1_840, 2_260])
        #expect(LyricsWordHighlight.activeWordIndex(in: words, elapsedMilliseconds: 1_500) == 1)
    }

    @Test func shortLineIntervalCompressesWordStarts() {
        let structured = StructuredLyrics(
            lang: "en",
            synced: true,
            line: [
                Line(value: "a b c d", start: 0),
                Line(value: "next", start: 1_000),
            ]
        )
        let words = LyricsWordHighlight.displayLines(for: structured)[0].words
        #expect(words.map(\.startMilliseconds) == [0, 250, 500, 750])
    }

    @Test func plainLyricsHaveNoWordTimings() {
        let structured = StructuredLyrics(
            lang: "en",
            synced: false,
            line: [Line(value: "Plain line")]
        )
        let line = LyricsWordHighlight.displayLines(for: structured)[0]
        #expect(line.text == "Plain line")
        #expect(line.words.map(\.startMilliseconds) == [nil, nil])
        #expect(LyricsWordHighlight.activeWordIndex(in: line.words, elapsedMilliseconds: 5_000) == nil)
    }
}
