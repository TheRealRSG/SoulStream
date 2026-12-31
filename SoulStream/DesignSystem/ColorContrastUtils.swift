import SwiftUI

extension SoulStreamColors {
    // Relative luminance: #2BB8C4 ≈ 0.388; #07515C ≈ 0.067. Crossover at background L ≈ 0.176.
    private static let accentFgLight = Color(hex: "#2BB8C4")
    private static let accentFgDark  = Color(hex: "#07515C")
    private static let luminanceFgLight: Double = 0.388
    private static let luminanceFgDark:  Double = 0.067
    private static let fgCrossoverLuminance: Double = 0.176
    static var contrastThreshold: Double = 3.0

    /// Returns whichever accentForeground variant achieves WCAG 2.1 contrast (≥3.0:1)
    /// against `background`. When neither passes (dead zone), returns accentFgDark.
    /// When both pass, prefers higher contrast. Falls back to `accentFgDark` when
    /// sRGB extraction is unavailable.
    static func accentForeground(on background: Color) -> Color {
        guard let lBg = sRGBLuminance(of: background) else { return accentFgDark }
        let cLight = contrastRatio(lBg, luminanceFgLight)
        let cDark  = contrastRatio(lBg, luminanceFgDark)
        let lightPasses = cLight >= contrastThreshold
        let darkPasses  = cDark  >= contrastThreshold
        if lightPasses != darkPasses { return lightPasses ? accentFgLight : accentFgDark }
        if !lightPasses { return accentFgDark }
        return lBg > fgCrossoverLuminance ? accentFgDark : accentFgLight
    }

    /// Chooses a white control surface for dark artwork, independently of device appearance.
    static func prefersLightControl(on background: Color) -> Bool {
        guard let lBg = sRGBLuminance(of: background) else { return false }
        let lightPasses = contrastRatio(lBg, luminanceFgLight) >= contrastThreshold
        let darkPasses  = contrastRatio(lBg, luminanceFgDark)  >= contrastThreshold
        if lightPasses != darkPasses { return lightPasses }
        if !lightPasses { return false }   // dead zone -> dark control
        return lBg <= fgCrossoverLuminance  // both pass -> light control only on a genuinely dark cover
    }

    static func heroButtonVariant(on dominantColor: Color) -> (background: Color, foreground: Color) {
        if prefersLightControl(on: dominantColor) {
            return (background: .white, foreground: dominantColor)
        }
        return (background: accentForeground(on: dominantColor), foreground: .white)
    }

    private static func sRGBLuminance(of color: Color) -> Double? {
        guard let (r, g, b) = sRGBComponents(of: color) else { return nil }
        return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
    }

    private static func contrastRatio(_ a: Double, _ b: Double) -> Double {
        let lighter = max(a, b)
        let darker  = min(a, b)
        return (lighter + 0.05) / (darker + 0.05)
    }

    private static func linearize(_ c: Double) -> Double {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    private static func sRGBComponents(of color: Color) -> (Double, Double, Double)? {
        let ui = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard ui.getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        return (Double(r), Double(g), Double(b))
    }
}
