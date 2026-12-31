import Foundation
import Observation

@Observable
@MainActor
final class LyricsSettings {
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var _source: LyricsSource
    @ObservationIgnored private var _cacheDownloads: Bool

    var source: LyricsSource {
        get {
            access(keyPath: \.source)
            return _source
        }
        set {
            withMutation(keyPath: \.source) {
                _source = newValue
            }
            defaults.set(newValue.rawValue, forKey: Self.sourceKey)
        }
    }

    var cacheDownloads: Bool {
        get { access(keyPath: \.cacheDownloads); return _cacheDownloads }
        set {
            withMutation(keyPath: \.cacheDownloads) { _cacheDownloads = newValue }
            defaults.set(newValue, forKey: Self.cacheDownloadsKey)
        }
    }

    static let defaultSource: LyricsSource = .automatic
    private static let sourceKey = "minidisc.lyrics.source"
    private static let cacheDownloadsKey = "soulstream.lyrics.cacheDownloads"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.string(forKey: Self.sourceKey)
        _source = LyricsSource(rawValue: stored ?? "") ?? Self.defaultSource
        _cacheDownloads = defaults.object(forKey: Self.cacheDownloadsKey) as? Bool ?? true
    }
}
