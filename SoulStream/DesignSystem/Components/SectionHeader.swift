import SwiftUI

struct SectionHeader: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title)
            .font(.soulStreamSectionTitle)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, SoulStreamSpacing.l)
            .padding(.vertical, SoulStreamSpacing.s)
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 0) {
        SectionHeader(title: "Albums")
        SectionHeader(title: "Top Tracks")
    }
}
