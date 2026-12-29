import SwiftUI

private struct SoulStreamPlayingAccentKey: EnvironmentKey {
    static let defaultValue: Color = SoulStreamColors.accent
}

extension EnvironmentValues {
    /// Override with accentForeground(on:) when indicators sit on artwork-derived backgrounds.
    var soulStreamPlayingAccent: Color {
        get { self[SoulStreamPlayingAccentKey.self] }
        set { self[SoulStreamPlayingAccentKey.self] = newValue }
    }
}
