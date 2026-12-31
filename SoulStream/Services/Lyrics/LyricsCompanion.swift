import Foundation
import SwiftSonic

/// Only pairs timed lines that actually match; never fabricates translations or vocal roles.
nonisolated enum LyricsCompanion {
    static func aligned(primary: StructuredLyrics, companion: StructuredLyrics) -> [String?] {
        let other = LyricsWordHighlight.displayLines(for: companion)
        if primary.synced && companion.synced {
            var used = Set<Int>()
            return primary.line.map { line in
                guard let start = line.start else { return nil }
                let target = Double(start) + Double(primary.offset)
                let candidate = companion.line.enumerated().compactMap { index, candidate -> (Int, Double)? in
                    guard !used.contains(index), let time = candidate.start else { return nil }
                    return (index, abs((Double(time) + Double(companion.offset)) - target))
                }.min { $0.1 < $1.1 }
                guard let candidate, candidate.1 <= 250 else { return nil }
                used.insert(candidate.0)
                return nonempty(other[candidate.0].text)
            }
        }
        guard primary.line.count == other.count else { return Array(repeating: nil, count: primary.line.count) }
        return other.map { nonempty($0.text) }
    }

    static func romanization(_ text: String) -> String? {
        guard let converted = text.applyingTransform(.toLatin, reverse: false),
              converted != text else { return nil }
        return nonempty(converted)
    }

    private static func nonempty(_ text: String) -> String? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
