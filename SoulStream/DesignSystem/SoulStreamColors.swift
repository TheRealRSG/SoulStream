import SwiftUI

public enum SoulStreamColors {
    
    public static let accent = Color("SoulStreamAccent")

    public static let accentBackground = Color("SoulStreamAccentBackground")

    public static let accentForeground = Color("SoulStreamAccentForeground")

    public static let backgroundPrimary = Color("SoulStreamBackgroundPrimary")

    public static let backgroundSecondary = Color("SoulStreamBackgroundSecondary")

    public static let backgroundTertiary = Color("SoulStreamBackgroundTertiary")

    public static let textPrimary = Color("SoulStreamTextPrimary")

    public static let textSecondary = Color("SoulStreamTextSecondary")

    public static let textTertiary = Color("SoulStreamTextTertiary")

    public static let separator = Color("SoulStreamSeparator")

    public static let border = Color("SoulStreamBorder")
    
    // MARK: — Accent Ramp (logo teal stops, light-mode only — gradients, artwork tints, brand chips).
    public enum AccentRamp {
        public static let v50  = Color(hex: "#EAF9FB")
        public static let v100 = Color(hex: "#D0F2F6")
        public static let v200 = Color(hex: "#A6E6EE")
        public static let v300 = Color(hex: "#6FD6E1")
        public static let v400 = Color(hex: "#2BB8C4")
        public static let v500 = Color(hex: "#0B7E8C") // brand chip base — keeps white legible (~4.8:1)
        public static let v600 = Color(hex: "#096672")
        public static let v700 = Color(hex: "#07515C")
        public static let v800 = Color(hex: "#063C46")
        public static let v900 = Color(hex: "#04272E")
    }
}

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255
        let g = Double((int >> 8)  & 0xFF) / 255
        let b = Double(int         & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}

// AccentColor mirrors SoulStreamAccent. Apply branded tints locally, not at WindowGroup,
// so secondary actions and alerts retain their contextual appearance.
