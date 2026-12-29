import Foundation

func postNavigateToAlbum(_ album: PlayerAlbumDestination) {
    NotificationCenter.default.post(
        name: .soulStreamNavigateToAlbum,
        object: album
    )
}

func postNavigateToArtist(track: DisplayableSong) {
    guard let artistId = track.artistId else { return }
    postNavigateToArtist(artistId: artistId, artistName: track.artist ?? "", coverArtId: track.coverArtId)
}

func postNavigateToArtist(artistId: String, artistName: String, coverArtId: String?) {
    NotificationCenter.default.post(
        name: .soulStreamNavigateToArtist,
        object: nil,
        userInfo: [
            "artistId":   artistId,
            "artistName": artistName,
            "coverArtId": coverArtId as Any
        ]
    )
}

func postNavigateToPlaylist(playlistId: String, name: String, coverArtId: String?) {
    NotificationCenter.default.post(
        name: .soulStreamNavigateToPlaylist,
        object: nil,
        userInfo: [
            "playlistId": playlistId,
            "name":       name,
            "coverArtId": coverArtId as Any
        ]
    )
}

/// A playlist was deleted (server-confirmed) from a detail surface. The playlist list observes this to reload,
/// so the deleted playlist disappears on return without a manual refresh — and without an `.onAppear` reload.
func postPlaylistDeleted() {
    NotificationCenter.default.post(name: .soulStreamPlaylistDeleted, object: nil)
}

extension Notification.Name {
    static let soulSyncOpenSignIn = Notification.Name("soulSyncOpenSignIn")
    static let soulStreamNavigateToLibrary = Notification.Name("soulStreamNavigateToLibrary")
    static let soulStreamNavigateToDownloads = Notification.Name("soulStreamNavigateToDownloads")
    static let soulStreamNavigateToAlbum    = Notification.Name("soulStreamNavigateToAlbum")
    static let soulStreamNavigateToArtist   = Notification.Name("soulStreamNavigateToArtist")
    static let soulStreamNavigateToPlaylist = Notification.Name("soulStreamNavigateToPlaylist")
    static let soulStreamPlaylistDeleted    = Notification.Name("soulstream.playlistDeleted")
    static let soulStreamOfflineLibraryChanged = Notification.Name("soulstream.offlineLibraryChanged")
    static let soulStreamFavoritesChanged = Notification.Name("soulstream.favoritesChanged")
    static let soulStreamPlaylistsChanged   = Notification.Name("soulstream.playlistsChanged")
    static let soulStreamMoodPlaylistsChanged = Notification.Name("soulstream.moodPlaylistsChanged")
    static let lidarrLibraryDidChange     = Notification.Name("soulstream.lidarrLibraryDidChange")
    static let lidarrQueueDidChange       = Notification.Name("soulstream.lidarrQueueDidChange")
}

func postOfflineLibraryChanged() {
    NotificationCenter.default.post(name: .soulStreamOfflineLibraryChanged, object: nil)
}
