import SwiftUI

struct SoulStreamPagedRows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        let rowsPerPage = 4
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: SoulStreamSpacing.l) {
                ForEach(Array(stride(from: 0, to: items.count, by: rowsPerPage)), id: \.self) { start in
                    let page = items[start..<min(start + rowsPerPage, items.count)]
                    VStack(spacing: 0) {
                        ForEach(page) { item in
                            row(item).padding(.vertical, SoulStreamSpacing.xs)
                            if item.id != page.last?.id {
                                Divider().padding(.leading, shelfRowArtworkSize + SoulStreamSpacing.l)
                            }
                        }
                    }
                    .containerRelativeFrame(.horizontal) { length, _ in length - SoulStreamSpacing.s }
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, SoulStreamSpacing.l, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
    }
}

private let shelfRowArtworkSize: CGFloat = 52

struct SoulStreamShelfRowLabel<Cover: View>: View {
    let title: String
    let subtitle: String?
    var inLibrary = false
    @ViewBuilder let cover: () -> Cover

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: SoulStreamSpacing.l) {
            cover()
                .frame(width: shelfRowArtworkSize, height: shelfRowArtworkSize)
                .soulStreamCoverStyle(cornerRadius: SoulStreamCornerRadius.standard)
            VStack(alignment: .leading, spacing: 2) {
                LibraryPresenceTitle(title: title, inLibrary: inLibrary).font(.soulStreamCellTitle)
                if let subtitle, !subtitle.isEmpty {
                    Text(verbatim: subtitle).font(.soulStreamCellSubtitle).foregroundStyle(.secondary)
                }
            }
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
