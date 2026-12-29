import SwiftUI

enum SoulStreamSpacing {
    static let xs: CGFloat    = 4
    static let s: CGFloat     = 8
    static let m: CGFloat     = 12
    static let l: CGFloat     = 16   // default horizontal screen padding
    static let xl: CGFloat    = 20
    static let xxl: CGFloat   = 24   // between sections
    static let xxxl: CGFloat  = 32
    static let xxxxl: CGFloat = 48

    /// Bottom scroll margin reserved for the iOS tabViewBottomAccessory mini player,
    /// which floats over tab content without extending the safe area.
    static let miniPlayerBottomMargin: CGFloat = 80
}

enum SoulStreamCornerRadius {
    static let xs: CGFloat       = 4
    static let s: CGFloat        = 6
    static let standard: CGFloat = 8    // all cover arts, most cards
    static let large: CGFloat     = 12   // full-player cover art, sheets
    static let hero: CGFloat      = 20   // Wrapped stat hero, year card
    static let pill: CGFloat      = 999
}

enum SoulStreamShadow {
    static let coverRadius: CGFloat  = 8
    static let coverY: CGFloat       = 4
    static let coverOpacity: Double  = 0.15
}

struct ContentWidthModifier: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        content
    }
}

extension View {
    func soulStreamContentWidth() -> some View {
        modifier(ContentWidthModifier())
    }

    /// Hides the iOS 26 scroll-edge effect (the soft blur the system fades under top bars). Used on the
    /// immersive detail scroll views, where the cover scrolls under a transparent nav bar and the blur would
    /// otherwise flicker in/out behind it.
    func soulStreamHideTopScrollEdgeEffect() -> some View {
        scrollEdgeEffectHidden(true, for: .top)
    }
}

struct SoulStreamCoverModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .overlay {
                if colorScheme == .dark {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .stroke(Color.soulStreamCoverBorder, lineWidth: 1)
                }
            }
    }
}

extension View {
    func soulStreamCoverStyle(cornerRadius: CGFloat = SoulStreamCornerRadius.standard) -> some View {
        modifier(SoulStreamCoverModifier(cornerRadius: cornerRadius))
    }
}
