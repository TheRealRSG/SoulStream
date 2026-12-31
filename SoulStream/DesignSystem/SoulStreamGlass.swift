import SwiftUI

extension View {
    /// Applies a Liquid Glass surface for controls and floating chrome.
    /// Keep content cards on standard surfaces; reserve glass for the control layer.
    func soulStreamGlass<S: Shape>(
        in shape: S = Capsule(),
        interactive: Bool = false,
        tint: Color? = nil
    ) -> some View {
        glassEffect(glassStyle(tint: tint, interactive: interactive), in: shape)
    }

    private func glassStyle(tint: Color?, interactive: Bool) -> Glass {
        var style = Glass.regular
        if let tint { style = style.tint(tint) }
        if interactive { style = style.interactive() }
        return style
    }
}
