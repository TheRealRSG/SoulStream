import SwiftUI

struct PlaylistFeaturedArtistsShelf: View {
    let artists: [FeaturedArtist]
    let onSelect: (FeaturedArtist) -> Void

    var body: some View {
        SoulStreamShelf {
            SoulStreamCarouselHeader("Featured Artists", showsChevron: false)
                .accessibilityAddTraits(.isHeader)
        } content: {
            ForEach(artists) { artist in
                Button {
                    onSelect(artist)
                } label: {
                    ArtistPortraitCell(name: artist.name, size: SoulStreamCarouselMetrics.artistArtwork) {
                        FeaturedArtistAvatar(artist: artist, size: SoulStreamCarouselMetrics.artistArtwork)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("playlist.featured.artist.\(artist.id)")
            }
        }
        .padding(.top, SoulStreamSpacing.m)
    }
}
