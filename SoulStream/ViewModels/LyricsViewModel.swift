import SwiftUI
import SwiftSonic

@Observable
@MainActor
final class LyricsViewModel {
    private let lyricsService: LyricsService
    private let playerService: any PlayerServiceProtocol
    private let playerState: PlayerState
    private let track: DisplayableSong
    private let serverId: UUID
    private let source: LyricsSource
    private let networkAllowed: @MainActor () -> Bool

    private(set) var state: State = .loading
    private(set) var currentLineIndex: Int?
    private(set) var currentWordIndex: Int?
    private(set) var displayLines: [LyricsDisplayLine] = []
    private(set) var availableLanguages: [String] = []
    var selectedLanguage: String?
    var companionLanguage: String? {
        didSet { updateCompanionLines() }
    }
    var showRomanization = false {
        didSet { updateRomanization() }
    }
    private(set) var companionLines: [String?] = []
    private(set) var romanizedLines: [String?] = []
    var autoScrollEnabled: Bool = true
    private(set) var isUserScrolling: Bool = false

    private var lyricsList: LyricsList?
    private var trackingTask: Task<Void, Never>?
    private(set) var resumeTask: Task<Void, Never>?
    private let resumeDelay: Duration
    private var isShown = false

    nonisolated enum State: Equatable {
        case loading
        case loaded(StructuredLyrics)
        case empty
        case unsupported
        case error(String)
    }

    init(
        track: DisplayableSong,
        serverId: UUID,
        source: LyricsSource,
        lyricsService: LyricsService,
        playerService: any PlayerServiceProtocol,
        playerState: PlayerState,
        networkAllowed: @escaping @MainActor () -> Bool = { true },
        resumeDelay: Duration = .seconds(3)
    ) {
        self.track = track
        self.serverId = serverId
        self.source = source
        self.lyricsService = lyricsService
        self.playerService = playerService
        self.playerState = playerState
        self.networkAllowed = networkAllowed
        self.resumeDelay = resumeDelay
    }

    isolated deinit {
        trackingTask?.cancel()
        resumeTask?.cancel()
    }

    func load() async {
        state = .loading
        displayLines = []
        romanizedLines = []
        companionLines = []
        currentLineIndex = nil
        currentWordIndex = nil
        do {
            let list = try await lyricsService.fetchLyrics(
                for: track,
                serverId: serverId,
                source: source,
                allowNetwork: networkAllowed()
            )
            lyricsList = list
            applyCurrentLanguage()
        } catch LyricsError.notSupportedByServer {
            state = .unsupported
        } catch LyricsError.notFound {
            state = .empty
        } catch let error as LyricsError {
            state = .error(networkErrorMessage(from: error))
        } catch {
            state = .error(error.localizedDescription)
        }
    }

    func update(elapsedMs: Int) {
        guard case .loaded(let structured) = state, structured.synced else {
            currentLineIndex = nil
            currentWordIndex = nil
            return
        }
        let adjustedMs = elapsedMs - structured.offset
        var newIndex: Int? = nil
        for (index, line) in structured.line.enumerated() {
            guard let start = line.start else { continue }
            if start <= adjustedMs {
                newIndex = index
            } else {
                break
            }
        }
        if newIndex != currentLineIndex {
            currentLineIndex = newIndex
        }
        let newWordIndex: Int?
        if let newIndex, displayLines.indices.contains(newIndex) {
            newWordIndex = LyricsWordHighlight.activeWordIndex(
                in: displayLines[newIndex].words,
                elapsedMilliseconds: adjustedMs
            )
        } else {
            newWordIndex = nil
        }
        if newWordIndex != currentWordIndex {
            currentWordIndex = newWordIndex
        }
    }

    func userTapped(lineIndex: Int) {
        guard case .loaded(let structured) = state, structured.synced else { return }
        guard lineIndex < structured.line.count else { return }
        guard let startMs = structured.line[lineIndex].start else { return }
        let targetSeconds = TimeInterval(startMs + structured.offset) / 1000.0
        Task { [weak self] in
            await self?.playerService.seek(to: targetSeconds)
        }
    }

    func userStartedScrolling() {
        isUserScrolling = true
        resumeTask?.cancel()
        resumeTask = Task { [weak self, resumeDelay] in
            try? await Task.sleep(for: resumeDelay)
            guard !Task.isCancelled else { return }
            self?.isUserScrolling = false
        }
    }

    func userStoppedScrolling() {
        userStartedScrolling()
    }

    func selectLanguage(_ lang: String) {
        guard selectedLanguage != lang else { return }
        selectedLanguage = lang
        currentLineIndex = nil
        currentWordIndex = nil
        applyCurrentLanguage()
    }

    var isPlaying: Bool { playerState.playbackState == .playing }

    var trackID: String { track.id }

    var activeLanguage: String? {
        guard case .loaded(let lyrics) = state else { return nil }
        return lyrics.lang == "xxx" ? "und" : lyrics.lang
    }

    var companionLanguages: [String] {
        availableLanguages.filter { $0 != activeLanguage && $0 != "und" && $0 != "xxx" }
    }

    var shareText: String? {
        guard case .loaded(let lyrics) = state else { return nil }
        return LyricsService.shareText(for: lyrics)
    }

    private var hasSyncedLyrics: Bool {
        if case .loaded(let structured) = state { return structured.synced }
        return false
    }

    /// Called when the lyrics view appears/disappears. The auto-scroll resume task is torn down on hide.
    func setVisible(_ visible: Bool) {
        isShown = visible
        if !visible {
            resumeTask?.cancel()
            resumeTask = nil
        }
        reconcileTracking()
    }

    func reconcileTracking() {
        if isShown && isPlaying && hasSyncedLyrics {
            startTimer()
        } else {
            stopTimer()
        }
    }

    private func startTimer() {
        guard trackingTask == nil else { return }
        trackingTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(150))
                } catch {
                    return
                }
                guard let self else { return }
                self.update(elapsedMs: Int(self.playerState.position * 1000))
            }
        }
    }

    private func stopTimer() {
        trackingTask?.cancel()
        trackingTask = nil
    }

    private func applyCurrentLanguage() {
        guard let list = lyricsList else { return }
        var seen = Set<String>()
        availableLanguages = list.structuredLyrics
            .compactMap { $0.lang == "xxx" ? "und" : $0.lang }
            .filter { seen.insert($0).inserted }
        let best = lyricsService.selectBestLanguage(from: list, preferred: selectedLanguage)
        currentLineIndex = nil
        currentWordIndex = nil
        displayLines = best.map(LyricsWordHighlight.displayLines(for:)) ?? []
        state = best.map { .loaded($0) } ?? .empty
        updateCompanionLines()
        updateRomanization()
        reconcileTracking()
    }

    private func updateRomanization() {
        romanizedLines = showRomanization ? displayLines.map { LyricsCompanion.romanization($0.text) } : []
    }

    private func updateCompanionLines() {
        guard case .loaded(let primary) = state, let companionLanguage,
              companionLanguage != activeLanguage,
              let list = lyricsList,
              let companion = list.structuredLyrics.first(where: { $0.lang == companionLanguage }) else {
            companionLines = []
            return
        }
        companionLines = LyricsCompanion.aligned(primary: primary, companion: companion)
    }

    private func networkErrorMessage(from error: LyricsError) -> String {
        if case .networkError(let msg) = error { return msg }
        return error.localizedDescription
    }
}
