import SwiftUI

enum SoulStreamCarouselMetrics {
    static let previewLimit = 10
    static let artistArtwork: CGFloat = 104
}

struct SoulStreamShelf<Header: View, Content: View>: View {
    @ViewBuilder let header: () -> Header
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: SoulStreamSpacing.s) {
            header()
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: SoulStreamSpacing.m) {
                    content()
                }
                .scrollTargetLayout()
                .padding(.horizontal, SoulStreamSpacing.l)
            }
            .scrollTargetBehavior(.viewAligned)
        }
    }
}

struct SoulStreamCarouselHeader: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let title: Text
    private let showsChevron: Bool
    private let horizontalPadding: CGFloat

    init(
        _ title: LocalizedStringResource,
        showsChevron: Bool,
        horizontalPadding: CGFloat = SoulStreamSpacing.l
    ) {
        self.title = Text(title)
        self.showsChevron = showsChevron
        self.horizontalPadding = horizontalPadding
    }

    fileprivate init(
        title: Text,
        showsChevron: Bool,
        horizontalPadding: CGFloat
    ) {
        self.title = title
        self.showsChevron = showsChevron
        self.horizontalPadding = horizontalPadding
    }

    var body: some View {
        HStack(alignment: .center, spacing: SoulStreamSpacing.s) {
            title
                .font(.soulStreamShelfTitle)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)

            Spacer(minLength: SoulStreamSpacing.s)

            if showsChevron {
                Image(systemName: "chevron.forward")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 24, height: 24)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, SoulStreamSpacing.xs)
    }
}

struct SoulStreamCarouselHeaderLink<Destination: View>: View {
    private let title: Text
    private let horizontalPadding: CGFloat
    private let destination: Destination
    private let showsNavigation: Bool

    init(
        _ title: LocalizedStringResource,
        itemCount: Int,
        visibleLimit: Int = SoulStreamCarouselMetrics.previewLimit,
        hasMore: Bool = false,
        horizontalPadding: CGFloat = SoulStreamSpacing.l,
        @ViewBuilder destination: () -> Destination
    ) {
        self.title = Text(title)
        self.horizontalPadding = horizontalPadding
        self.destination = destination()
        showsNavigation = itemCount > visibleLimit || hasMore
    }

    init(
        verbatim title: String,
        itemCount: Int,
        visibleLimit: Int = SoulStreamCarouselMetrics.previewLimit,
        hasMore: Bool = false,
        horizontalPadding: CGFloat = SoulStreamSpacing.l,
        @ViewBuilder destination: () -> Destination
    ) {
        self.title = Text(verbatim: title)
        self.horizontalPadding = horizontalPadding
        self.destination = destination()
        showsNavigation = itemCount > visibleLimit || hasMore
    }

    @ViewBuilder
    var body: some View {
        if showsNavigation {
            NavigationLink {
                destination
            } label: {
                header(showsChevron: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityHint("See all")
        } else {
            header(showsChevron: false)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func header(showsChevron: Bool) -> some View {
        SoulStreamCarouselHeader(
            title: title,
            showsChevron: showsChevron,
            horizontalPadding: horizontalPadding
        )
    }
}
