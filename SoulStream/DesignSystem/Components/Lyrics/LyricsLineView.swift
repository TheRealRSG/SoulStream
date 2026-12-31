import SwiftUI

struct LyricsLineView: View {
    let value: String
    let words: [TimedLyricWord]
    let index: Int
    let currentIndex: Int?
    let currentWordIndex: Int?
    let isSynced: Bool
    let voice: LyricsVoiceRole?
    let isTappable: Bool
    let onTap: () -> Void
    let onShare: () -> Void

    private var distance: Int {
        guard let currentIndex else { return 0 }
        return abs(index - currentIndex)
    }

    private var blurRadius: CGFloat {
        guard isSynced, currentIndex != nil else { return 0 }
        switch distance {
        case 0: return 0
        case 1: return 1.5
        case 2: return 3.5
        default: return 6
        }
    }

    private var opacity: Double {
        guard isSynced, currentIndex != nil else { return 1.0 }
        switch distance {
        case 0: return 1.0
        case 1: return 0.7
        case 2: return 0.4
        default: return 0.25
        }
    }

    private var scale: CGFloat {
        guard isSynced, currentIndex != nil else { return 1.0 }
        return distance == 0 ? 1.05 : 1.0
    }

    private var lineFont: Font {
        .system(voice == .background ? .title2 : .title, design: .rounded,
                weight: voice == .background ? .semibold : .bold)
    }

    private var isCurrentSyncedLine: Bool {
        guard isSynced, let currentIndex else { return false }
        return index == currentIndex && !words.isEmpty
    }

    private var lineText: Text {
        guard isCurrentSyncedLine else { return Text(value) }
        let activeWord = currentWordIndex ?? -1
        var attributed = AttributedString()
        for (wordIndex, word) in words.enumerated() {
            var run = AttributedString(word.text)
            run.foregroundColor = wordIndex <= activeWord
                ? Color.white
                : Color.white.opacity(0.35)
            attributed.append(run)
        }
        return Text(attributed)
    }

    var body: some View {
        Group {
            if isCurrentSyncedLine {
                lineText
            } else {
                lineText.foregroundStyle(.white.opacity(opacity))
            }
        }
        .font(lineFont)
        .multilineTextAlignment(voice == .duet ? .trailing : .leading)
        .frame(maxWidth: .infinity, alignment: voice == .duet ? .trailing : .leading)
        .blur(radius: blurRadius)
        .scaleEffect(scale, anchor: voice == .duet ? .trailing : .leading)
        .animation(.easeInOut(duration: 0.25), value: currentIndex)
        .animation(.easeInOut(duration: 0.12), value: currentWordIndex)
        .contentShape(Rectangle())
        .gesture(LongPressGesture(minimumDuration: 0.45).exclusively(before: TapGesture()).onEnded { result in
            switch result {
            case .first:
                if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    HapticFeedback.light.trigger()
                    onShare()
                }
            case .second:
                if isTappable { onTap() }
            }
        })
        .accessibilityAction(named: Text("Share Lyrics")) {
            if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { onShare() }
        }
        .accessibilityAction {
            if isTappable { onTap() }
        }
        .accessibilityAddTraits(isTappable ? .isButton : [])
        .accessibilityIdentifier("lyrics.line.\(index)")
    }
}
