import SwiftUI

struct ReorderIndicator: View {
    var isActive: Bool = false

    @Environment(\.soulStreamPlayingAccent) private var playingAccent

    var body: some View {
        Image(systemName: "line.3.horizontal")
            .font(.soulStreamCaption)
            .foregroundStyle(isActive ? playingAccent : Color.secondary)
            .accessibilityLabel("Reorder")
    }
}

#Preview("Light") {
    HStack(spacing: SoulStreamSpacing.l) {
        ReorderIndicator()
        ReorderIndicator(isActive: true)
    }
    .padding()
}

#Preview("Dark") {
    HStack(spacing: SoulStreamSpacing.l) {
        ReorderIndicator()
        ReorderIndicator(isActive: true)
    }
    .padding()
    .preferredColorScheme(.dark)
}
