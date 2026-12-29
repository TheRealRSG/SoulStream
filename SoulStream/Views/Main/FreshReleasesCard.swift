import SwiftUI

struct FreshReleasesCard: View {
    private let cellWidth: CGFloat = 140

    let releases: [AlbumRecommendation]
    let isLoading: Bool
    let isListenBrainzConnected: Bool
    let onSeeAll: () -> Void
    var zoomNamespace: Namespace.ID? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: SoulStreamSpacing.s) {
            freshReleasesHeader

            if isLoading {
                skeletonScroll
            } else if !releases.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: SoulStreamSpacing.s) {
                        ForEach(releases, id: \.self) { release in
                            FreshReleaseAlbumCell(
                                release: release,
                                zoomSourceId: release.id ?? "\(release.artistName)-\(release.title)",
                                zoomNamespace: zoomNamespace
                            )
                            .frame(width: cellWidth)
                        }
                        FreshReleasesSeeAllCell(onSeeAll: onSeeAll)
                            .frame(width: cellWidth)
                    }
                    .padding(.horizontal, SoulStreamSpacing.m)
                }
            } else if !isListenBrainzConnected {
                emptyStatePlaceholder(
                    icon: "waveform.circle",
                    message: "Connect ListenBrainz in Settings to discover fresh releases based on your listening history."
                )
            } else {
                emptyStatePlaceholder(
                    icon: "music.note.list",
                    message: "No fresh releases found based on your recent listening history."
                )
            }
        }
    }

    @ViewBuilder
    private var freshReleasesHeader: some View {
        if releases.isEmpty {
            SoulStreamCarouselHeader(
                "Fresh Releases",
                showsChevron: false,
                horizontalPadding: SoulStreamSpacing.m
            )
            .accessibilityAddTraits(.isHeader)
        } else {
            Button(action: onSeeAll) {
                SoulStreamCarouselHeader(
                    "Fresh Releases",
                    showsChevron: true,
                    horizontalPadding: SoulStreamSpacing.m
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Fresh Releases")
            .accessibilityHint("See all")
        }
    }

    private func emptyStatePlaceholder(icon: String, message: LocalizedStringKey) -> some View {
        VStack(spacing: SoulStreamSpacing.s) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(.secondary)
            Text(message)
                .font(.soulStreamCaption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 168)
        .padding(.horizontal, SoulStreamSpacing.m)
    }

    private var skeletonScroll: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: SoulStreamSpacing.s) {
                ForEach(0..<6, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: SoulStreamSpacing.xs) {
                        SkeletonBlock(width: 140, height: 140, cornerRadius: SoulStreamCornerRadius.standard)
                        SkeletonBlock(width: 110, height: 12)
                        SkeletonBlock(width: 80, height: 10)
                    }
                    .frame(width: 140)
                }
            }
            .padding(.horizontal, SoulStreamSpacing.m)
        }
        .allowsHitTesting(false)
    }
}

private struct FreshReleasesSeeAllCell: View {
    let onSeeAll: () -> Void

    var body: some View {
        Button(action: onSeeAll) {
            VStack(alignment: .leading, spacing: SoulStreamSpacing.xs) {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        ZStack {
                            RoundedRectangle(cornerRadius: SoulStreamCornerRadius.standard, style: .continuous)
                                .fill(Color.soulStreamAccent.opacity(0.08))
                            Image(systemName: "chevron.forward")
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(Color.soulStreamAccent)
                                .frame(width: 44, height: 44)
                        }
                    }
                Text("Past 90 days")
                    .font(.soulStreamCaption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("See all")
        .accessibilityHint("Past 90 days")
    }
}

struct FreshReleaseAlbumCell: View {
    let release: AlbumRecommendation
    var zoomSourceId: String? = nil
    var zoomNamespace: Namespace.ID? = nil

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f
    }()

    var body: some View {
        NavigationLink(value: release) {
            cellContent
        }
        .buttonStyle(.plain)
        .soulStreamMatchedTransitionSource(id: zoomSourceId, in: zoomNamespace)
    }

    private var cellContent: some View {
        VStack(alignment: .leading, spacing: SoulStreamSpacing.xs) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    ExternalCoverView(url: release.coverArtURL) {
                        Color.secondary.opacity(0.2)
                    }
                }
                .soulStreamCoverStyle()

            CoverCardMetadata(
                title: release.title,
                subtitle: release.artistName,
                detail: release.releaseDate.map {
                    Self.relativeFormatter.localizedString(for: $0, relativeTo: Date())
                }
            )
        }
    }
}
