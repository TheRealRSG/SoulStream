import Foundation
import SwiftSonic

/// A display-sized lyric token together with its start time in the track timeline.
///
/// Timings come from Enhanced LRC `<mm:ss.xx>` word tags when the provider supplies them.
/// Line-synced lyrics get evenly paced timings inside the line's own interval so the active
/// line still fills word by word; plain lyrics keep `nil` timings.
nonisolated struct TimedLyricWord: Equatable, Sendable {
    let text: String
    let startMilliseconds: Int?
}

nonisolated struct LyricsDisplayLine: Equatable, Sendable {
    let text: String
    let words: [TimedLyricWord]
    var voice: LyricsVoiceRole? = nil
}

nonisolated enum LyricsVoiceRole: Equatable, Sendable { case background, duet }

nonisolated enum LyricsVoiceMarkup {
    private static let expression = try! NSRegularExpression(
        pattern: #"^\s*(?:<\d{1,3}:\d{2}(?:[\.:]\d{1,3})?>\s*)*\[(background|backing|duet)\]\s*"#,
        options: [.caseInsensitive]
    )

    static func parse(_ raw: String) -> (String, LyricsVoiceRole?) {
        guard let match = expression.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              let valueRange = Range(match.range(at: 1), in: raw),
              let labelRange = Range(match.range, in: raw) else { return (raw, nil) }
        let role: LyricsVoiceRole = raw[valueRange].lowercased() == "duet" ? .duet : .background
        let prefix = String(raw[labelRange])
        guard let marker = prefix.range(of: #"\[(?:background|backing|duet)\]\s*"#, options: [.regularExpression, .caseInsensitive]) else {
            return (raw, nil)
        }
        var result = raw
        let lower = raw.index(labelRange.lowerBound, offsetBy: prefix.distance(from: prefix.startIndex, to: marker.lowerBound))
        let upper = raw.index(labelRange.lowerBound, offsetBy: prefix.distance(from: prefix.startIndex, to: marker.upperBound))
        result.removeSubrange(lower..<upper)
        return (result, role)
    }
}

nonisolated enum LyricsWordHighlight {
    private static let wordTagExpression = try! NSRegularExpression(
        pattern: #"<(\d{1,3}):(\d{2})(?:[\.:](\d{1,3}))?>"#
    )
    private static let fallbackWordStepMilliseconds = 420.0
    private static let minimumEstimatedLineDuration = 1_200.0
    private static let maximumEstimatedLineDuration = 8_000.0

    /// Parses Enhanced LRC word tags, returning the stripped text and timed word tokens.
    /// Returns `nil` when the line has no enhanced word tags.
    static func enhancedLine(from raw: String) -> (text: String, words: [TimedLyricWord])? {
        let fullRange = NSRange(raw.startIndex..<raw.endIndex, in: raw)
        let matches = wordTagExpression.matches(in: raw, range: fullRange)
        guard !matches.isEmpty else { return nil }

        var words: [TimedLyricWord] = []
        var cursor = raw.startIndex
        var pendingStart: Int?

        for match in matches {
            guard let range = Range(match.range, in: raw) else { continue }
            appendTokens(String(raw[cursor..<range.lowerBound]), start: pendingStart, to: &words)
            cursor = range.upperBound
            pendingStart = timestampMilliseconds(for: match, in: raw)
        }
        appendTokens(String(raw[cursor...]), start: pendingStart, to: &words)

        let text = words.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        return (text, words)
    }

    static func plainText(from raw: String) -> String {
        enhancedLine(from: raw)?.text ?? raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Expands a full set of lyrics into display lines with per-word timings.
    static func displayLines(for structured: StructuredLyrics) -> [LyricsDisplayLine] {
        structured.line.enumerated().map { index, line in
            let (value, voice) = LyricsVoiceMarkup.parse(line.value)
            if let enhanced = enhancedLine(from: value) {
                let fallback = line.start
                    ?? enhanced.words.compactMap(\.startMilliseconds).first
                    ?? 0
                let words = enhanced.words.map {
                    TimedLyricWord(
                        text: $0.text,
                        startMilliseconds: $0.startMilliseconds ?? fallback
                    )
                }
                return LyricsDisplayLine(text: enhanced.text, words: words, voice: voice)
            }

            let tokens = tokenize(value)
            if structured.synced, let start = line.start {
                let nextStart = index + 1 < structured.line.count
                    ? structured.line[index + 1].start
                    : nil
                return LyricsDisplayLine(
                    text: value,
                    words: interpolatedWords(tokens, lineStart: start, nextLineStart: nextStart),
                    voice: voice
                )
            }
            return LyricsDisplayLine(
                text: value,
                words: tokens.map { TimedLyricWord(text: $0, startMilliseconds: nil) },
                voice: voice
            )
        }
    }

    static func activeWordIndex(
        in words: [TimedLyricWord],
        elapsedMilliseconds: Int
    ) -> Int? {
        var active: Int?
        for (index, word) in words.enumerated() {
            guard let start = word.startMilliseconds else { continue }
            if start <= elapsedMilliseconds {
                active = index
            } else {
                break
            }
        }
        return active
    }

    private static func appendTokens(
        _ text: String,
        start: Int?,
        to words: inout [TimedLyricWord]
    ) {
        for token in tokenize(text) {
            words.append(TimedLyricWord(text: token, startMilliseconds: start))
        }
    }

    /// Splits text into word tokens while keeping each token's trailing whitespace so
    /// concatenating the tokens reproduces the original spacing.
    private static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var previousWasWhitespace = true

        for character in text {
            if character.isWhitespace {
                current.append(character)
                previousWasWhitespace = true
            } else {
                if previousWasWhitespace,
                   !current.isEmpty,
                   !current.allSatisfy(\.isWhitespace) {
                    tokens.append(current)
                    current = ""
                }
                current.append(character)
                previousWasWhitespace = false
            }
        }
        if !current.isEmpty {
            if current.allSatisfy(\.isWhitespace), !tokens.isEmpty {
                tokens[tokens.count - 1] += current
            } else {
                tokens.append(current)
            }
        }
        return tokens
    }

    private static func interpolatedWords(
        _ tokens: [String],
        lineStart: Int,
        nextLineStart: Int?
    ) -> [TimedLyricWord] {
        guard !tokens.isEmpty else { return [] }
        let wordCount = tokens.count
        let preferredDuration = min(
            max(Double(wordCount) * fallbackWordStepMilliseconds, minimumEstimatedLineDuration),
            maximumEstimatedLineDuration
        )
        let availableDuration: Double
        if let nextLineStart, nextLineStart > lineStart {
            availableDuration = Double(nextLineStart - lineStart)
        } else {
            availableDuration = preferredDuration
        }
        let span = min(availableDuration, preferredDuration)
        let step = min(fallbackWordStepMilliseconds, span / Double(wordCount))
        return tokens.enumerated().map { offset, token in
            TimedLyricWord(
                text: token,
                startMilliseconds: lineStart + Int((Double(offset) * step).rounded())
            )
        }
    }

    private static func timestampMilliseconds(
        for match: NSTextCheckingResult,
        in source: String
    ) -> Int? {
        guard let minuteRange = Range(match.range(at: 1), in: source),
              let secondRange = Range(match.range(at: 2), in: source),
              let minutes = Int(source[minuteRange]),
              let seconds = Int(source[secondRange]),
              seconds < 60 else {
            return nil
        }

        var fractionMilliseconds = 0
        if match.range(at: 3).location != NSNotFound,
           let fractionRange = Range(match.range(at: 3), in: source) {
            let fraction = String(source[fractionRange])
            switch fraction.count {
            case 1: fractionMilliseconds = (Int(fraction) ?? 0) * 100
            case 2: fractionMilliseconds = (Int(fraction) ?? 0) * 10
            default: fractionMilliseconds = Int(fraction.prefix(3)) ?? 0
            }
        }
        return ((minutes * 60) + seconds) * 1_000 + fractionMilliseconds
    }
}
