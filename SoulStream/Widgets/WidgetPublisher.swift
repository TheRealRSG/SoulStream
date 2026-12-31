import SwiftUI
import SwiftSonic
import WidgetKit
import UIKit

@MainActor
enum WidgetPublisher {
    private static var libraryRevision: UInt64 = 0
    private static var playerRevision: UInt64 = 0

    static func updateLibrary(serverID: UUID, recent: [AlbumID3], favorites: [AlbumID3], cache: ArtworkImageCache) {
        libraryRevision &+= 1
        let revision = libraryRevision
        var snapshot = SoulStreamWidgetStorage.read()
        if snapshot.serverID != serverID { snapshot = SoulStreamWidgetSnapshot(serverID: serverID) }
        func convert(_ albums: [AlbumID3]) -> [SoulStreamWidgetAlbum] {
            albums.prefix(6).map { album in
                let cover = album.coverArt ?? album.id
                let image = cache.cachedImage(for: cover, tier: .thumb) ?? cache.cachedImage(for: cover, tier: .hero)
                return SoulStreamWidgetAlbum(id: album.id, title: album.name, artist: album.artist,
                                             coverID: album.coverArt, artwork: thumbnailData(image))
            }
        }
        snapshot.recentlyPlayed = convert(recent)
        snapshot.favorites = convert(favorites)
        saveIfChanged(snapshot)
        // Home artwork often resolves just after its feed; publish the actual images as they arrive.
        let covers = Array(Set((recent.prefix(3) + favorites.prefix(3)).map { $0.coverArt ?? $0.id }))
        Task { @MainActor in
            for cover in covers {
                _ = await cache.load(coverArtId: cover, tier: .thumb)
                guard !Task.isCancelled, libraryRevision == revision,
                      SoulStreamWidgetStorage.read().serverID == serverID else { return }
            }
            var refreshed = SoulStreamWidgetStorage.read()
            guard libraryRevision == revision, refreshed.serverID == serverID else { return }
            refreshed.recentlyPlayed = convert(recent)
            refreshed.favorites = convert(favorites)
            saveIfChanged(refreshed)
        }
    }

    static func updatePlayer(serverID: UUID?, state: PlayerState, cache: ArtworkImageCache) {
        playerRevision &+= 1
        let revision = playerRevision
        var snapshot = SoulStreamWidgetStorage.read()
        if snapshot.serverID != serverID {
            libraryRevision &+= 1
            snapshot = SoulStreamWidgetSnapshot(serverID: serverID)
        }
        snapshot.currentTitle = state.isLiveStream ? state.currentRadio?.name : state.currentTrack?.title
        snapshot.currentArtist = state.isLiveStream ? nil : state.currentTrack?.artist
        let coverID = state.isLiveStream ? nil : state.currentTrack?.coverArtId
        snapshot.currentArtwork = coverID.flatMap { thumbnailData(cache.cachedImage(for: $0, tier: .thumb)) }
        snapshot.isPlaying = state.playbackState == .playing
        saveIfChanged(snapshot)
        guard let coverID, snapshot.currentArtwork == nil else { return }
        Task { @MainActor in
            let image = await cache.load(coverArtId: coverID, tier: .thumb)
            guard !Task.isCancelled, playerRevision == revision else { return }
            var refreshed = SoulStreamWidgetStorage.read()
            guard refreshed.serverID == serverID else { return }
            refreshed.currentArtwork = thumbnailData(image)
            saveIfChanged(refreshed)
        }
    }

    private static func saveIfChanged(_ snapshot: SoulStreamWidgetSnapshot) {
        guard SoulStreamWidgetStorage.read() != snapshot else { return }
        SoulStreamWidgetStorage.write(snapshot)
        WidgetCenter.shared.reloadTimelines(ofKind: SoulStreamWidgetStorage.kind)
        WidgetCenter.shared.reloadTimelines(ofKind: SoulStreamWidgetStorage.playerKind)
    }

    private static func thumbnailData(_ image: UIImage?) -> Data? {
        guard let image, image.size.width > 0, image.size.height > 0 else { return nil }
        let side: CGFloat = 128
        let scale = max(side / image.size.width, side / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2,
                                  width: size.width, height: size.height))
        }.jpegData(compressionQuality: 0.55)
    }
}
