import SwiftUI

struct EmptyStateView: View {
    struct Action {
        let label: LocalizedStringKey
        let handler: () -> Void
    }

    let systemImage: String
    let title: LocalizedStringKey
    var subtitle: LocalizedStringKey? = nil
    var action: Action? = nil

    var body: some View {
        VStack(spacing: SoulStreamSpacing.l) {
            Image(systemName: systemImage)
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(.secondary)

            VStack(spacing: SoulStreamSpacing.s) {
                Text(title)
                    .font(.soulStreamSectionTitle)
                    .multilineTextAlignment(.center)
                if let subtitle {
                    Text(subtitle)
                        .font(.soulStreamBody)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 280)
                }
            }

            if let action {
                Button(action.label, action: action.handler)
                    .buttonStyle(.borderedProminent)
                    .tint(Color.soulStreamAccent)
            }
        }
        .padding(SoulStreamSpacing.xxxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview("With action") {
    EmptyStateView(
        systemImage: "magnifyingglass",
        title: "No Results",
        subtitle: "Try another category or search term.",
        action: .init(label: "Clear") {}
    )
}

#Preview("Minimal") {
    EmptyStateView(systemImage: "arrow.down.circle", title: "No Downloads")
        .preferredColorScheme(.dark)
}
