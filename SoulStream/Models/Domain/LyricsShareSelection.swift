import Foundation

/// Keeps the original lyric indices so repeated lines remain independently selectable.
nonisolated struct LyricsShareSelection: Sendable {
    nonisolated struct Line: Identifiable, Equatable, Sendable {
        let id: Int
        let text: String
    }

    static let characterLimit = 500
    let lines: [Line]
    private(set) var selectedIDs: Set<Int>

    init(displayLines: [LyricsDisplayLine], initialIndex: Int? = nil) {
        lines = displayLines.enumerated().compactMap { index, line in
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : Line(id: index, text: text)
        }
        let initial = lines.first(where: { $0.id == initialIndex }) ?? lines.first
        selectedIDs = initial.map { [$0.id] } ?? []
    }

    var selectedText: String {
        lines.filter { selectedIDs.contains($0.id) }.map(\.text).joined(separator: "\n")
    }

    /// A single long line can always be shared; the limit prevents unbounded image rendering.
    @discardableResult
    mutating func toggle(_ id: Int) -> Bool {
        guard lines.contains(where: { $0.id == id }) else { return false }
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
            return true
        }
        var proposed = selectedIDs
        proposed.insert(id)
        let text = lines.filter { proposed.contains($0.id) }.map(\.text).joined(separator: "\n")
        guard proposed.count == 1 || text.count <= Self.characterLimit else { return false }
        selectedIDs = proposed
        return true
    }
}
