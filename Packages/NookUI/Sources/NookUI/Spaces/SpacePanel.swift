// Licensed under GPL-3.0. See LICENSE.

import SwiftUI
import NookDesign

extension Color {
    /// A panel in a space's colour, over a page or beside the icon sidebar.
    public static func spacePanel(_ accent: Color, dark: Bool) -> Color {
        accent.mix(with: Color(white: dark ? 0.09 : 0.97), by: dark ? 0.66 : 0.82)
    }
}

extension View {
    /// A view opened beside the sidebar is dark whatever the sidebar is: it takes none of the sidebar's colours.
    public func darkPanelContent() -> some View {
        environment(\.nookSidebarPalette, nil)
            .foregroundStyle(.white, .white.opacity(0.66), .white.opacity(0.46))
    }

    /// A popover's content on its space's colour, as every view opened beside the icon sidebar is.
    public func spacePopover(_ accent: Color?) -> some View {
        darkPanelContent()
            .presentationBackground(Color.spacePanel(accent ?? .gray, dark: true))
            .preferredColorScheme(.dark)
    }
}
