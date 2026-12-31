import Foundation
import Testing
import SwiftSonic
import SwiftUI
@testable import SoulStream

@Suite("Lyric share selection")
struct LyricsShareSelectionTests {
    private func line(_ value: String) -> LyricsDisplayLine {
        LyricsDisplayLine(text: value, words: [])
    }

    @Test func selectionKeepsOriginalOrderAndRepeatedLines() {
        var selection = LyricsShareSelection(displayLines: [line(" first "), line(""), line("repeat"), line("repeat")], initialIndex: 3)
        #expect(selection.selectedText == "repeat")
        let addedFirst = selection.toggle(0)
        let addedRepeat = selection.toggle(2)
        #expect(addedFirst && addedRepeat)
        #expect(selection.selectedText == "first\nrepeat\nrepeat")
        let removed = selection.toggle(3)
        #expect(removed)
        #expect(selection.selectedText == "first\nrepeat")
        let blank = selection.toggle(1)
        #expect(!blank)
    }

    @Test func selectionDefaultsToFirstNonemptyLineAndSupportsEmptySelection() {
        var selection = LyricsShareSelection(displayLines: [line(" "), line("one"), line("two")], initialIndex: 0)
        #expect(selection.selectedIDs == [1])
        let removed = selection.toggle(1)
        #expect(removed)
        #expect(selection.selectedText.isEmpty)
        let added = selection.toggle(2)
        #expect(added)
        #expect(selection.selectedText == "two")
        #expect(LyricsShareSelection(displayLines: []).selectedIDs.isEmpty)
    }

    @Test func limitsCombinedTextWithoutTruncatingASingleLongLine() {
        let long = String(repeating: "a", count: 501)
        var selection = LyricsShareSelection(displayLines: [line(long), line("next")])
        #expect(selection.selectedText == long)
        let rejected = selection.toggle(1)
        #expect(!rejected)
        #expect(selection.selectedText == long)
        let removed = selection.toggle(0)
        let added = selection.toggle(1)
        #expect(removed && added)
    }

    @Test func enhancedLyricsSelectWithoutTimingTags() {
        let lyrics = StructuredLyrics(synced: true, line: [
            Line(value: "<00:01.00>Hello <00:01.50>world", start: 1000),
            Line(value: "Next line", start: 3000)
        ])
        var selection = LyricsShareSelection(displayLines: LyricsWordHighlight.displayLines(for: lyrics), initialIndex: 1)
        let added = selection.toggle(0)
        #expect(added)
        #expect(selection.selectedText == "Hello world\nNext line")
    }

    @Test @MainActor func rendersShareCardAsAnImage() throws {
        let track = DisplayableSong(from: Song(id: "track", title: "Song", artist: "Artist"))
        let image = try #require(LyricsShareCardRenderer.render(text: "First line\nSecond line", track: track, artwork: nil, colors: [.teal, .black]))
        #expect(image.size.width == 360)
        #expect(image.size.height > 100)
        #expect(image.pngData() != nil)
    }
}
