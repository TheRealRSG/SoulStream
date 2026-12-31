import SwiftUI
import SwiftData
import SwiftSonic
import OSLog

import AVKit

private enum PlayerSurface { case player, queue }

private struct PlayerThemeKey: Equatable {
    let coverId: String?
    let override: Color?
}

private struct LyricsLoadKey: Equatable {
    let trackID: String?
    let source: LyricsSource
    let isRequested: Bool
}

private struct LyricsShareLoadRequest: Identifiable {
    let id = UUID()
    let track: DisplayableSong
    let serverID: UUID
    let source: LyricsSource
}

private struct FullPlayerBackground: View {
    let colors: [Color]

    var body: some View {
        LinearGradient(colors: PlayerBackgroundPalette.colors(from: colors),
                       startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }
}

struct FullPlayerView: View {
    @Environment(\.appContainer) private var container
    @Environment(DominantColorExtractor.self) private var colorExtractor
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var artworkNamespace: Namespace.ID? = nil
    var contentInsets: EdgeInsets = .init()
    var initialArtwork: PlayerArtworkSnapshot? = nil
    var dismissAction: () -> Void = {}

    @State private var vm = FullPlayerViewModel()
    @State private var playlistAddition = PlaylistAddition()
    @State private var showLyrics = false
    @State private var surface: PlayerSurface = .player
    @State private var lyricsViewModel: LyricsViewModel?
    @State private var lyricsShareRequest: LyricsShareLoadRequest?
    @State private var lyricsSharePresentation: LyricsSharePresentation?
    @State private var trackSwipe = TrackSwipeInteraction()
    @Namespace private var morphNS

    // MARK: - Player layout

    private static let playerCoverHPadding: CGFloat = SoulStreamSpacing.xxl
    private static let playerHorizontalPadding: CGFloat = SoulStreamSpacing.xxxl
    private static let playerTopGap: CGFloat = 36
    private static let playerCoverToTitleGap: CGFloat = SoulStreamSpacing.xl
    private static let playerControlsSpacing: CGFloat = SoulStreamSpacing.xl

    private var lyricsTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 12))
    }

    var body: some View {
        @Bindable var playlistAddition = playlistAddition

        if let playerState = container?.playerState {
            let lyricsSource = container?.lyricsSettings.source ?? .automatic
            let lyricsLoadKey = LyricsLoadKey(
                trackID: playerState.currentTrack?.id,
                source: lyricsSource,
                isRequested: showLyrics
            )
            let themeCoverId: String? = playerState.isLiveStream
                ? playerState.currentRadio?.coverArt
                : (playerState.currentTrack?.coverArtId ?? playerState.currentTrack?.id)
            content(playerState)
                .task(id: PlayerThemeKey(coverId: themeCoverId, override: colorExtractor.colorOverride(for: themeCoverId ?? ""))) {
                    await vm.updateColors(for: themeCoverId, colorExtractor: colorExtractor, container: container, reduceMotion: reduceMotion)
                }
                .task(id: lyricsLoadKey) {
                    if playerState.currentTrack?.usesSubsonicID == false {
                        showLyrics = false
                        lyricsViewModel = nil
                        return
                    }
                    guard showLyrics,
                          let track = playerState.currentTrack, track.usesSubsonicID,
                          let serverId = container?.serverState.activeServer?.id,
                          let lyricsService = container?.lyricsService,
                          let playerService = container?.playerService else {
                        lyricsViewModel = nil
                        return
                    }
                    let newVM = LyricsViewModel(
                        track: track,
                        serverId: serverId,
                        source: lyricsSource,
                        lyricsService: lyricsService,
                        playerService: playerService,
                        playerState: playerState,
                        networkAllowed: { container?.serverState.isOnline == true }
                    )
                    lyricsViewModel = newVM
                    await newVM.load()
                }
                .sheet(item: $playlistAddition.request) { request in
                    AddToPlaylistSheet(request: request)
                }
                .sheet(item: $lyricsSharePresentation) { presentation in
                    LyricsShareSheet(presentation: presentation)
                }
                .task(id: lyricsShareRequest?.id) {
                    await prepareLyricsShare(playerState)
                }
                .onChange(of: playerState.currentTrack?.id) { _, _ in
                    lyricsShareRequest = nil
                }
                .onChange(of: container?.serverState.activeServer?.id) { _, _ in
                    lyricsShareRequest = nil
                }
                .onChange(of: container?.lyricsSettings.source) { _, _ in
                    lyricsShareRequest = nil
                }
                .environment(playlistAddition)
        }
    }

    @ViewBuilder
    private func content(_ playerState: PlayerState) -> some View {
        let coverArtId = playerState.isLiveStream
            ? (playerState.currentRadio?.coverArt ?? "")
            : (playerState.currentTrack?.coverArtId ?? playerState.currentTrack?.id ?? "")
        // Use the memoized color on the first frame while the view model catches up.
        let colors = colorExtractor.cachedBackgroundColors(for: coverArtId)
            ?? (vm.coverArtID == coverArtId ? vm.backgroundColors
                : Array(repeating: colorExtractor.cachedColor(for: coverArtId) ?? .black, count: 4))
        let showingQueue = isQueueVisible(playerState)

        surfaceStack(playerState, coverArtId: coverArtId, showingQueue: showingQueue)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .soulStreamContentWidth()
            .padding(contentInsets)
            .environment(\.colorScheme, .dark)
            .environment(\.soulStreamPlayingAccent, SoulStreamColors.accent)
        .background {
            FullPlayerBackground(colors: colors)
        }
    }

    @ViewBuilder
    private func surfaceStack(
        _ playerState: PlayerState,
        coverArtId: String,
        showingQueue: Bool
    ) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                flowGap((showLyrics || showingQueue) ? 44 : Self.playerTopGap)

                if showLyrics && !showingQueue {
                    HStack(spacing: SoulStreamSpacing.m) {
                        Color.clear
                        .frame(width: 44, height: 44)
                        .matchedGeometryEffect(id: "playerArtwork", in: artworkNamespace ?? morphNS, isSource: true)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Album artwork")
                        .accessibilityIdentifier("player.lyrics.artwork")

                        TrackInfoSection(
                            playerState: playerState,
                            container: container,
                            contentColor: vm.contentColor,
                            secondaryContentColor: vm.secondaryContentColor,
                            compact: true,
                            isLoadingLyricsShare: lyricsShareRequest != nil,
                            onShareLyrics: { requestLyricsShare(playerState) }
                        )
                        .matchedGeometryEffect(id: "lyricsTrackInfo", in: morphNS)
                    }
                    .padding(.horizontal, Self.playerHorizontalPadding)
                    .padding(.bottom, SoulStreamSpacing.s)
                    .transition(.identity)
                }

                ZStack {
                    if showLyrics {
                        Group {
                            if let lyricsVM = lyricsViewModel {
                                LyricsView(viewModel: lyricsVM) { index in
                                    requestLyricsShare(playerState, initialIndex: index)
                                }
                                    .padding(.horizontal, 20)
                                    .mask(
                                        LinearGradient(
                                            stops: [
                                                .init(color: .clear, location: 0),
                                                .init(color: .black, location: 0.1),
                                                .init(color: .black, location: 0.8),
                                                .init(color: .clear, location: 1)
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                            } else {
                                ProgressView()
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(lyricsTransition)
                        .zIndex(1)
                    } else if showingQueue {
                        flowingQueueContent(playerState)
                            .transition(.opacity)
                    }

                    // The same artwork follows the active player, queue, or lyrics placeholder.
                    flowingCover(playerState, coverArtId: coverArtId, isSource: !showingQueue && !showLyrics)
                        .allowsHitTesting(!showingQueue && !showLyrics)
                        .padding(.horizontal, (showingQueue || showLyrics) ? 0 : Self.playerCoverHPadding)
                        .zIndex(2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                flowGap(Self.playerCoverToTitleGap)

                if !showingQueue && !showLyrics {
                    TrackInfoSection(
                        playerState: playerState,
                        container: container,
                        contentColor: vm.contentColor,
                        secondaryContentColor: vm.secondaryContentColor,
                        trackSwipe: trackSwipe,
                        isLoadingLyricsShare: lyricsShareRequest != nil,
                        onShareLyrics: { requestLyricsShare(playerState) }
                    )
                    .matchedGeometryEffect(id: "lyricsTrackInfo", in: morphNS)
                    .padding(.horizontal, Self.playerHorizontalPadding)
                    .transition(.identity)
                }

                if !playerState.isLiveStream {
                    ScrubberView(
                        playerState: playerState,
                        playerService: container?.playerService,
                        contentColor: vm.contentColor,
                        secondaryContentColor: vm.secondaryContentColor
                    )
                    .padding(.horizontal, Self.playerHorizontalPadding)
                    .padding(.top, SoulStreamSpacing.m)
                    .disabled(!playerState.isPlaybackAvailable)
                    .opacity(playerState.isPlaybackAvailable ? 1.0 : 0.4)
                }

                PlaybackControlsView(
                    playerState: playerState,
                    playerService: container?.playerService,
                    isPlaybackAvailable: playerState.isPlaybackAvailable,
                    keepsPauseIcon: trackSwipe.keepsPauseIcon,
                    contentColor: vm.contentColor
                )
                .padding(.top, Self.playerControlsSpacing)

                if dynamicTypeSize < .accessibility1 {
                    VolumeSection(contentColor: vm.contentColor, secondaryContentColor: vm.secondaryContentColor)
                        .padding(.horizontal, Self.playerHorizontalPadding)
                        .padding(.top, Self.playerControlsSpacing)
                }

                flowGap((showLyrics || showingQueue) ? SoulStreamSpacing.xs : 40)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduceMotion ? nil : .smooth(duration: 0.46), value: showLyrics)
            .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: surface)

            BottomToolbar(
                showLyrics: $showLyrics,
                surface: $surface,
                isLiveStream: playerState.isLiveStream,
                secondaryContentColor: vm.secondaryContentColor,
                accentColor: SoulStreamColors.accent,
                playerState: playerState
            )
            .padding(.top, SoulStreamSpacing.s)
            .padding(.bottom, SoulStreamSpacing.l)
        }
        .overlay(alignment: .top) {
            topBar
        }
    }

    private func flowGap(_ floor: CGFloat) -> some View {
        Color.clear.frame(minHeight: floor, maxHeight: floor)
    }

    private func flowingCover(_ playerState: PlayerState, coverArtId: String, isSource: Bool) -> some View {
        GeometryReader { geo in
            let artworkSide = min(geo.size.width, geo.size.height)
            PlayerArtworkView(id: coverArtId,
                              isPlaying: playerState.playbackState == .playing,
                              animationEnabled: isSource && !playerState.isLiveStream,
                              initialImage: initialArtwork?.id == coverArtId ? initialArtwork?.image : nil)
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: isSource ? SoulStreamCornerRadius.large : SoulStreamCornerRadius.standard,
                        style: .continuous
                    )
                )
                .matchedGeometryEffect(id: "playerArtwork", in: artworkNamespace ?? morphNS, isSource: isSource)
                .frame(width: isSource ? artworkSide : nil, height: isSource ? artworkSide : nil)
                .shadow(
                    color: isSource ? Color.black.opacity(0.28) : .clear,
                    radius: 18,
                    y: 10
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .trackSwipeGesture(
                    interaction: trackSwipe,
                    playerState: playerState,
                    playerService: container?.playerService,
                    reduceMotion: reduceMotion,
                    isEnabled: isSource && playerState.isPlaybackAvailable && !playerState.isLiveStream
                )
                .accessibilityIdentifier("player.artwork")
        }
    }

    private func flowingQueueContent(_ playerState: PlayerState) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: SoulStreamSpacing.m) {
                Color.clear
                    .frame(width: 56, height: 56)
                    .matchedGeometryEffect(id: "playerArtwork", in: artworkNamespace ?? morphNS, isSource: true)

                TrackInfoSection(
                    playerState: playerState,
                    container: container,
                    contentColor: vm.contentColor,
                    secondaryContentColor: vm.secondaryContentColor,
                    compact: true,
                    isLoadingLyricsShare: lyricsShareRequest != nil,
                    onShareLyrics: { requestLyricsShare(playerState) }
                )
            }
            .padding(.horizontal, SoulStreamSpacing.l)
            .padding(.top, SoulStreamSpacing.s)

            queuePills(playerState)
                .padding(.horizontal, SoulStreamSpacing.l)
                .padding(.vertical, SoulStreamSpacing.m)

            InlineQueueList(
                playerState: playerState,
                contentColor: vm.contentColor,
                secondaryContentColor: vm.secondaryContentColor,
                loadArtwork: true
            )
            .environment(\.colorScheme, .dark)
            .frame(maxWidth: .infinity, minHeight: 120, maxHeight: .infinity)

        }
    }

    // MARK: - Surfaces

    private func isQueueVisible(_ playerState: PlayerState) -> Bool {
        surface == .queue && !playerState.isLiveStream
    }

    private func queuePills(_ playerState: PlayerState) -> some View {
        HStack(spacing: SoulStreamSpacing.s) {
            queuePill(systemImage: "shuffle", isActive: playerState.isShuffled,
                      label: playerState.isShuffled ? "Shuffle On" : "Shuffle Off") {
                Task { await container?.playerService.toggleShuffle() }
            }
            queuePill(systemImage: playerState.repeatMode.systemImage, isActive: playerState.repeatMode != .off,
                      label: "Repeat") {
                Task { await container?.playerService.setRepeatMode(playerState.repeatMode.next) }
            }
            queuePill(systemImage: "infinity", isActive: playerState.isAutoExtendEnabled && playerState.currentTrack?.usesSubsonicID != false,
                      label: "Auto-extend with Smart Shuffle") {
                Task { await container?.playerService.setAutoExtendEnabled(!playerState.isAutoExtendEnabled) }
            }
            .disabled(playerState.currentTrack?.usesSubsonicID == false)
        }
    }

    private func queuePill(systemImage: String, isActive: Bool, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        // The fixed active color keeps 4.7:1 contrast with its white glyph.
        return Button {
            HapticFeedback.light.trigger()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.body)
                .foregroundStyle(isActive ? Color.white : vm.secondaryContentColor)
                .frame(height: 24)
                .frame(maxWidth: .infinity)
                .padding(.vertical, SoulStreamSpacing.s)
                .background {
                    Capsule().fill(isActive ? SoulStreamColors.AccentRamp.v500 : vm.contentColor.opacity(0.12))
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var topBar: some View {
        Button {
            dismissAction()
        } label: {
            Capsule()
                .fill(vm.contentColor.opacity(0.4))
                .frame(width: 60, height: 5)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .top)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close player")
    }

    private func requestLyricsShare(_ playerState: PlayerState, initialIndex: Int? = nil) {
        guard let track = playerState.currentTrack, let container else { return }
        if let lyricsViewModel, lyricsViewModel.trackID == track.id,
           case .loaded(let lyrics) = lyricsViewModel.state {
            presentLyricsShare(lyrics, track: track, initialIndex: initialIndex)
            return
        }
        guard let serverID = container.serverState.activeServer?.id else { return }
        lyricsShareRequest = LyricsShareLoadRequest(track: track, serverID: serverID, source: container.lyricsSettings.source)
    }

    private func prepareLyricsShare(_ playerState: PlayerState) async {
        guard let request = lyricsShareRequest, let container else { return }
        let lyrics: StructuredLyrics?
        do {
            let list = try await container.lyricsService.fetchLyrics(
                for: request.track, serverId: request.serverID, source: request.source,
                allowNetwork: container.serverState.isOnline
            )
            lyrics = container.lyricsService.selectBestLanguage(from: list)
        } catch {
            lyrics = nil
        }
        guard !Task.isCancelled, lyricsShareRequest?.id == request.id,
              playerState.currentTrack?.id == request.track.id,
              container.serverState.activeServer?.id == request.serverID else { return }
        lyricsShareRequest = nil
        if let lyrics {
            presentLyricsShare(lyrics, track: request.track, initialIndex: nil)
        } else {
            container.toastService.showError(String(localized: "No lyrics available"))
        }
    }

    private func presentLyricsShare(_ lyrics: StructuredLyrics, track: DisplayableSong, initialIndex: Int?) {
        let lines = LyricsWordHighlight.displayLines(for: lyrics)
        guard !LyricsShareSelection(displayLines: lines).lines.isEmpty else {
            container?.toastService.showError(String(localized: "No lyrics available"))
            return
        }
        lyricsSharePresentation = LyricsSharePresentation(
            track: track, lines: lines, initialIndex: initialIndex, colors: vm.backgroundColors,
            serverID: container?.serverState.activeServer?.id
        )
    }

}

// MARK: - Track info section (own @Query for reactive favorite state)

private struct TrackInfoSection: View {
    let playerState: PlayerState
    let container: AppContainer?
    let contentColor: Color
    let secondaryContentColor: Color
    var compact: Bool = false
    var trackSwipe: TrackSwipeInteraction?
    var isLoadingLyricsShare: Bool = false
    var onShareLyrics: () -> Void

    @Query private var favoriteMatches: [FavoriteRecord]
    @Environment(PlaylistAddition.self) private var playlistAddition
    @State private var shareRequest: DisplayableSong?
    @State private var preparedShare: PreparedTrackShare?
    @State private var trackInformation: DisplayableSong?
    @State private var trackCredits: DisplayableSong?
    @State private var showListenTogether = false

    init(
        playerState: PlayerState,
        container: AppContainer?,
        contentColor: Color,
        secondaryContentColor: Color,
        compact: Bool = false,
        trackSwipe: TrackSwipeInteraction? = nil,
        isLoadingLyricsShare: Bool = false,
        onShareLyrics: @escaping () -> Void
    ) {
        self.playerState = playerState
        self.container = container
        self.contentColor = contentColor
        self.secondaryContentColor = secondaryContentColor
        self.compact = compact
        self.trackSwipe = trackSwipe
        self.isLoadingLyricsShare = isLoadingLyricsShare
        self.onShareLyrics = onShareLyrics
        let cid = playerState.currentTrack?.id ?? ""
        _favoriteMatches = Query(filter: #Predicate<FavoriteRecord> { $0.itemType == "song" && $0.itemId == cid })
    }

    private var isFavorite: Bool { favoriteMatches.contains { $0.serverId == container?.serverState.activeServer?.id } }
    private var isOnline: Bool { container?.serverState.isOnline == true }

    private var albumDestination: PlayerAlbumDestination? {
        PlayerAlbumDestination(track: playerState.currentTrack,
                               serverID: container?.serverState.activeServer?.id,
                               isLiveStream: playerState.isLiveStream, isOnline: isOnline,
                               offlineAlbumIDs: container?.offlineLibrary.snapshot.albumIDs ?? [])
    }

    var body: some View {
        HStack(alignment: .top, spacing: SoulStreamSpacing.m) {
            trackMetadata
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())

            HStack(spacing: SoulStreamSpacing.s) {
                if !playerState.isLiveStream && playerState.currentTrack?.usesSubsonicID != false {
                    Button {
                        toggleFavorite()
                    } label: {
                        Image(systemName: isFavorite ? "star.fill" : "star")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(contentColor)
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(playerState.currentTrack == nil || playerState.currentTrack?.usesSubsonicID == false)
                    .accessibilityLabel(isFavorite ? "Remove from Favorites" : "Add to Favorites")
                    .accessibilityIdentifier("player.favorite")
                }

                Menu {
                    if playerState.currentTrack?.isLocalFile == true {
                        localMusicMenu
                    } else if playerState.currentTrack?.aurralFile != nil {
                        Button("Get Info", systemImage: "info.circle") { trackInformation = playerState.currentTrack }
                    } else if !playerState.isLiveStream {
                        ControlGroup {
                            if let track = playerState.currentTrack {
                                Button {
                                    shareRequest = track
                                } label: {
                                    Label("Share", systemImage: "square.and.arrow.up.fill")
                                }
                                .disabled(shareRequest != nil || playerState.currentTrack?.usesSubsonicID == false)
                            }

                            if isFavorite {
                                Button("Undo", systemImage: "star.slash.fill") {
                                    toggleFavorite()
                                }
                                .disabled(playerState.currentTrack == nil)
                            } else {
                                Button("Favorite", systemImage: "star.fill") {
                                    toggleFavorite()
                                }
                                .disabled(playerState.currentTrack == nil)
                            }
                        }

                        Divider()
                        Button {
                            guard let album = albumDestination else { return }
                            postNavigateToAlbum(album)
                        } label: {
                            Label("Go to Album", systemImage: "music.note.square.stack")
                            if let albumName = playerState.currentTrack?.albumName, !albumName.isEmpty {
                                Text(albumName)
                            }
                        }
                        .disabled(albumDestination == nil)
                        .accessibilityIdentifier("player.goToAlbum")
                        Button {
                            goToArtist()
                        } label: {
                            Label("Go to Artist", systemImage: "music.mic")
                            if let artist = playerState.currentTrack?.artist, !artist.isEmpty {
                                Text(artist)
                            }
                        }
                        .disabled(playerState.currentTrack?.artist == nil || !isOnline || playerState.currentTrack?.usesSubsonicID == false)
                        Button("Get Info", systemImage: "info.circle") {
                            trackInformation = playerState.currentTrack
                        }
                        .disabled(playerState.currentTrack == nil)
                        Divider()
                        Button("Save Queue as Playlist", systemImage: "text.badge.plus") {
                            playlistAddition.present(songs: playerState.queue, createsPlaylist: true)
                        }
                        .disabled(!isOnline || playerState.queue.isEmpty || playerState.queue.contains { !$0.usesSubsonicID })
                        .accessibilityIdentifier("queue.savePlaylist")
                        Button("Add to Playlist...", systemImage: "music.note.list") {
                            if let track = playerState.currentTrack {
                                playlistAddition.present(track)
                            }
                        }
                        .disabled(!isOnline || playerState.currentTrack == nil || playerState.currentTrack?.usesSubsonicID == false)
                        Divider()
                        Button("Instant Mix", systemImage: instantMixSymbol) {
                            guard let track = playerState.currentTrack else { return }
                            startInstantMix(from: .song(id: track.id), using: container, startingWith: track)
                        }
                        .disabled(!isOnline || playerState.currentTrack == nil || playerState.currentTrack?.usesSubsonicID == false)
                        Divider()
                        Button("Listen Together", systemImage: "person.2.wave.2") {
                            showListenTogether = true
                        }
                        Divider()
                    }
                    if let track = playerState.currentTrack, !playerState.isLiveStream {
                        if track.credits?.isEmpty == false {
                            Button("View Credits", systemImage: "person.text.rectangle") {
                                trackCredits = track
                            }
                            .accessibilityIdentifier("player.viewCredits")
                        }
                        if track.usesSubsonicID {
                            Button("Share Lyrics", systemImage: "quote.bubble") {
                                onShareLyrics()
                            }
                            .disabled(isLoadingLyricsShare)
                            .accessibilityIdentifier("player.shareLyrics")
                        }
                    }
                    if container?.serverState.activeServer != nil && playerState.currentTrack?.usesSubsonicID != false {
                        Button {
                            Task { await triggerSmartShuffle() }
                        } label: {
                            Label("Smart Shuffle", systemImage: "shuffle.circle")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(contentColor)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .menuOrder(.fixed)
                .buttonStyle(.plain)
                .tint(.primary)
                .accessibilityLabel("More options")
                .accessibilityIdentifier("player.moreOptions")
            }
        }
        .sheet(item: $preparedShare) { share in
            shareSheet(for: share)
        }
        .sheet(item: $trackInformation) { track in
            TrackInformationSheet(track: track)
        }
        .sheet(item: $trackCredits) { track in
            TrackCreditsSheet(track: track)
        }
        .sheet(isPresented: $showListenTogether) {
            CollaborativeSessionView()
        }
        .task(id: shareRequest?.id) {
            await prepareRequestedShare()
        }
    }

    @ViewBuilder
    private var trackMetadata: some View {
        if !compact,
           !playerState.isLiveStream,
           playerState.isPlaybackAvailable,
           let trackSwipe {
            SwipeableTrackMetadata(
                playerState: playerState,
                playerService: container?.playerService,
                interaction: trackSwipe
            ) { song, isCurrent in
                metadata(for: song, isCurrent: isCurrent)
            }
        } else {
            metadata(for: playerState.currentTrack, isCurrent: true)
        }
    }

    private func metadata(for song: DisplayableSong?, isCurrent: Bool) -> some View {
        VStack(alignment: .leading, spacing: SoulStreamSpacing.xs) {
            metadataTitle(
                playerState.isLiveStream ? (playerState.currentRadio?.name ?? "") : (song?.title ?? ""),
                usesMarquee: isCurrent && !compact && !playerState.isLiveStream
            )

            if isCurrent, let status = playerState.playbackStatusMessage {
                Text(status)
                    .font(.callout)
                    .foregroundStyle(secondaryContentColor)
                    .lineLimit(2)
            } else if playerState.isLiveStream {
                Text("Live Radio")
                    .font(.subheadline)
                    .foregroundStyle(secondaryContentColor)
                    .lineLimit(1)
            } else {
                metadataSubtitle(for: song, isCurrent: isCurrent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func metadataTitle(_ title: String, usesMarquee: Bool) -> some View {
        if usesMarquee {
            MarqueeTrackMetadataText(
                text: title,
                font: .title2,
                weight: .bold,
                color: contentColor
            )
        } else {
            Text(title)
                .font(compact ? .soulStreamSectionTitle : .title2)
                .fontWeight(compact ? .semibold : .bold)
                .foregroundStyle(contentColor)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    @ViewBuilder
    private func metadataSubtitle(for song: DisplayableSong?, isCurrent: Bool) -> some View {
        if let artist = song?.artist {
            if isCurrent && song?.aurralFile == nil {
                Button {
                    goToArtist()
                } label: {
                    artistLabel(artist, usesMarquee: !compact)
                }
                .buttonStyle(.plain)
                .disabled(!isOnline && song?.isLocalFile != true)
            } else {
                artistLabel(artist, usesMarquee: false)
            }
        }
    }

    @ViewBuilder
    private func artistLabel(_ artist: String, usesMarquee: Bool) -> some View {
        if usesMarquee {
            MarqueeTrackMetadataText(
                text: artist,
                font: .title3,
                weight: .regular,
                color: secondaryContentColor
            )
        } else {
            Text(artist)
                .font(compact ? .subheadline : .title3)
                .foregroundStyle(secondaryContentColor)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private func prepareRequestedShare() async {
        guard let track = shareRequest else { return }
        let share = await container?.trackSharingService.prepareShare(
            for: track,
            serverIsReachable: isOnline
        )
        guard !Task.isCancelled, shareRequest?.id == track.id else { return }
        shareRequest = nil
        preparedShare = share
    }

    @ViewBuilder
    private func shareSheet(for share: PreparedTrackShare) -> some View {
        switch share {
        case .publicLink(let url):
            SystemShareSheet(item: url)
        case .metadata(let text):
            SystemShareSheet(item: text)
        }
    }

    private func toggleFavorite() {
        guard let songId = playerState.currentTrack?.id, !songId.isEmpty else { return }
        HapticFeedback.light.trigger()
        let wasFavorite = isFavorite
        Task {
            if wasFavorite {
                await container?.toastService.perform { try await container?.favoritesService.unstar(itemType: .song, itemId: songId) }
            } else {
                await container?.toastService.perform { try await container?.favoritesService.star(itemType: .song, itemId: songId) }
            }
        }
    }

    private func goToArtist() {
        guard let track = playerState.currentTrack else { return }
        if track.isLocalFile {
            navigateToLocalMusic(.artists)
            return
        }
        if track.artistId != nil {
            postNavigateToArtist(track: track)
            return
        }
        guard let name = track.artist else { return }
        Task {
            guard let c = container,
                  let result = try? await c.libraryService.search(name),
                  let found = result.artist?.first else { return }
            postNavigateToArtist(artistId: found.id, artistName: found.name, coverArtId: found.coverArt)
        }
    }

    @ViewBuilder
    private var localMusicMenu: some View {
        Button("Go to Album", systemImage: "music.note.square.stack") { navigateToLocalMusic(.albums) }
            .accessibilityIdentifier("player.goToAlbum")
        Button("Go to Artist", systemImage: "music.mic") { navigateToLocalMusic(.artists) }
            .accessibilityIdentifier("player.goToArtist")
        Button("Get Info", systemImage: "info.circle") { trackInformation = playerState.currentTrack }
    }

    private func navigateToLocalMusic(_ category: LocalMusicCategory) {
        guard let destination = LocalMusicDestination(track: playerState.currentTrack, category: category) else { return }
        NotificationCenter.default.post(name: .soulStreamNavigateToAlbum, object: destination)
    }

    private func triggerSmartShuffle() async {
        guard let container else { return }
        do {
            try await container.playerService.playSmartShuffle()
        } catch {
            container.toastService.showError(smartShuffleErrorMessage(from: error))
        }
    }

    private func smartShuffleErrorMessage(from error: Error) -> String {
        if case SoulStreamError.smartShuffleEmpty = error {
            return String(localized: "Smart Shuffle unavailable — try playing some tracks first or download more music for offline use.")
        }
        return String(localized: "Smart Shuffle failed. Please try again.")
    }
}

private struct ScrubberView: View {
    let playerState: PlayerState
    let playerService: (any PlayerServiceProtocol)?
    let contentColor: Color
    let secondaryContentColor: Color

    @State private var isDragging = false
    @State private var isSeeking = false
    @State private var seekRequestID: UInt64 = 0
    @State private var displayPosition: TimeInterval = 0

    private var effectiveDuration: TimeInterval {
        playerState.duration > 0 ? playerState.duration : (playerState.currentTrack?.duration ?? 0)
    }

    // Keep the requested position visible until AVPlayer confirms the seek.
    private var positionBinding: Binding<TimeInterval> {
        Binding(
            get: { (isDragging || isSeeking) ? displayPosition : playerState.position },
            set: { newValue in displayPosition = newValue }
        )
    }

    var body: some View {
        VStack(spacing: SoulStreamSpacing.xs) {
            ProgressSlider(
                value: positionBinding,
                total: effectiveDuration,
                onEditingChanged: { editing in
                    isDragging = editing
                    seekRequestID &+= 1
                    if !editing {
                        isSeeking = true
                        let requestID = seekRequestID
                        let target = displayPosition
                        Task {
                            defer { if requestID == seekRequestID { isSeeking = false } }
                            await playerService?.seek(to: target)
                        }
                    }
                },
                trackColor: contentColor.opacity(0.2),
                fillColor: contentColor.opacity(0.95),
                isInteracting: isDragging || isSeeking
            )

            ScrubberTimeLabels(
                playerState: playerState,
                effectiveDuration: effectiveDuration,
                overridePosition: (isDragging || isSeeking) ? displayPosition : nil,
                color: secondaryContentColor
            )
        }
    }
}

/// Isolates periodic position updates from the slider's drag state.
private struct ScrubberTimeLabels: View {
    let playerState: PlayerState
    let effectiveDuration: TimeInterval
    let overridePosition: TimeInterval?
    let color: Color

    var body: some View {
        let shown = overridePosition ?? playerState.position
        HStack {
            Text(Duration.seconds(shown).formatted(.time(pattern: .minuteSecond)))
                .font(.soulStreamCaption)
                .foregroundStyle(color)
                .monospacedDigit()
            Spacer()
            Text(
                verbatim: "-\(Duration.seconds(max(effectiveDuration - shown, 0)).formatted(.time(pattern: .minuteSecond)))"
            )
                .font(.soulStreamCaption)
                .foregroundStyle(color)
                .monospacedDigit()
        }
    }
}

struct ProgressSlider: View {
    @Binding var value: TimeInterval
    let total: TimeInterval
    let onEditingChanged: (Bool) -> Void
    var trackColor: Color = Color.white.opacity(0.2)
    var fillColor: Color = Color.white.opacity(0.95)
    var height: CGFloat = 32
    var trackHeight: CGFloat = 5
    var isInteracting: Bool = false

    @State private var isDragging = false
    @State private var dragValue: TimeInterval?

    var body: some View {
        GeometryReader { geo in
            let trackW = geo.size.width

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(trackColor)

                Capsule()
                    .fill(fillColor)
                    .frame(width: progressWidth(in: trackW))
                    .animation(nil, value: value)
            }
            .frame(height: isDragging ? 12 : trackHeight)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isDragging)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        // Avoid propagating NaN before the track has a measured width.
                        guard trackW > 0, total > 0, total.isFinite else { return }
                        if !isDragging {
                            isDragging = true
                            onEditingChanged(true)
                            HapticFeedback.light.trigger()
                        }
                        let ratio = gesture.location.x / trackW
                        let clampedRatio = max(0, min(1, ratio))
                        dragValue = total * clampedRatio
                        value = dragValue ?? value
                    }
                    .onEnded { _ in
                        guard total > 0, total.isFinite else { return }
                        isDragging = false
                        dragValue = nil
                        onEditingChanged(false)
                    }
            )
        }
        .frame(height: height)
        .accessibilityLabel("Playback position")
        .accessibilityValue(Duration.seconds(value).formatted(.time(pattern: .minuteSecond)))
        .accessibilityAdjustableAction { direction in
            let step = total * 0.05
            switch direction {
            case .increment:
                value = min(value + step, total)
                onEditingChanged(false)
            case .decrement:
                value = max(value - step, 0)
                onEditingChanged(false)
            @unknown default: break
            }
        }
    }

    private func progressWidth(in totalWidth: CGFloat) -> CGFloat {
        guard total > 0 else { return 0 }
        let displayedValue = dragValue ?? value
        return min(totalWidth, max(0, (CGFloat(displayedValue) / CGFloat(total)) * totalWidth))
    }
}

private struct PlaybackControlsView: View {
    @Environment(\.appContainer) private var container
    let playerState: PlayerState
    let playerService: (any PlayerServiceProtocol)?
    var isPlaybackAvailable: Bool = true
    var keepsPauseIcon: Bool = false
    let contentColor: Color

    var body: some View {
        let showsPause = keepsPauseIcon || playerState.wantsPlayback

        HStack(spacing: SoulStreamSpacing.xxxxl) {
            if !playerState.isLiveStream {
                Button {
                    HapticFeedback.light.trigger()
                    Task { await container?.toastService.perform { try await playerService?.skipToPrevious() } }
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.title)
                        .foregroundStyle(contentColor)
                        .frame(width: 56, height: 56)
                }
                .disabled(playerState.queue.isEmpty)
                .accessibilityLabel("Skip to previous")
            }

            Button {
                HapticFeedback.medium.trigger()
                Task {
                    await playerService?.togglePlayPause()
                }
            } label: {
                Image(systemName: showsPause ? "pause.fill" : "play.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(isPlaybackAvailable ? contentColor : contentColor.opacity(0.4))
                    .frame(width: 80, height: 80)
            }
            .disabled(!isPlaybackAvailable)
            .accessibilityLabel(showsPause ? "Pause" : "Play")
            .accessibilityValue(playerState.playbackStatusMessage ?? "")

            if !playerState.isLiveStream {
                Button {
                    HapticFeedback.light.trigger()
                    Task { await container?.toastService.perform { try await playerService?.skipToNext() } }
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.title)
                        .foregroundStyle(contentColor)
                        .frame(width: 56, height: 56)
                }
                .disabled(playerState.queue.isEmpty)
                .accessibilityLabel("Skip to next")
            }
        }
    }
}

private struct BottomToolbar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var showLyrics: Bool
    @Binding var surface: PlayerSurface
    let isLiveStream: Bool
    let secondaryContentColor: Color
    let accentColor: Color
    let playerState: PlayerState

    var body: some View {
        HStack(spacing: SoulStreamSpacing.xxxxl) {
            if !isLiveStream {
                Button {
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.46)) {
                        if surface == .queue { surface = .player }
                        showLyrics.toggle()
                    }
                } label: {
                    Image(systemName: "quote.bubble")
                        .font(.title3)
                        .foregroundStyle(showLyrics && surface == .player ? accentColor : secondaryContentColor)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Lyrics")
                .disabled(playerState.currentTrack?.usesSubsonicID == false)
            }

            AirPlayRouteButton(tintColor: secondaryContentColor)
                .frame(width: 44, height: 44)

            if !isLiveStream {
                Button {
                    if surface == .queue {
                        surface = .player
                    } else {
                        surface = .queue
                        showLyrics = false
                    }
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.title3)
                        .foregroundStyle(surface == .queue ? accentColor : secondaryContentColor)
                        .overlay(alignment: .topTrailing) {
                            if let badge = playerState.queueModeBadge {
                                Image(systemName: badge)
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(Color.soulStreamAccent)
                                    .padding(2)
                                    .background(.background, in: Circle())
                                    .overlay(Circle().stroke(.background.opacity(0.5), lineWidth: 0.5))
                                    .offset(x: 6, y: -6)
                                    .transition(.scale.combined(with: .opacity))
                            }
                        }
                        .animation(.smooth(duration: 0.2), value: playerState.queueModeBadge)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Queue")
            }
        }
    }
}

private struct AirPlayRouteButton: UIViewRepresentable {
    var tintColor: Color = Color.white.opacity(0.7)

    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.activeTintColor = UIColor(Color.soulStreamAccent)
        view.tintColor = UIColor(tintColor)
        view.backgroundColor = .clear
        return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = UIColor(tintColor)
    }
}

private struct VolumeSection: View {
    let contentColor: Color
    let secondaryContentColor: Color

    var body: some View {
        HStack(spacing: SoulStreamSpacing.m) {
            Image(systemName: "speaker.fill")
                .font(.caption)
                .foregroundStyle(secondaryContentColor)
                .frame(width: 20)
                .accessibilityHidden(true)

            SystemVolumeView(contentColor: contentColor)

            Image(systemName: "speaker.wave.3.fill")
                .font(.caption)
                .foregroundStyle(secondaryContentColor)
                .frame(width: 20)
                .accessibilityHidden(true)
        }
    }
}
