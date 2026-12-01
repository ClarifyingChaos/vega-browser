// Licensed under GPL-3.0. See LICENSE.

import SwiftUI
import NookDesign

extension View {
    /// A view opened beside the sidebar is dark whatever the sidebar is: it takes none of the sidebar's colours.
    public func darkPanelContent() -> some View {
        environment(\.nookSidebarPalette, nil)
            .nookForeground(.white, .white.opacity(0.66), .white.opacity(0.46))
    }

    /// A popover's content on its space's colour, as every view opened beside the icon sidebar is.
    public func spacePopover() -> some View {
        darkPanelContent()
            .presentationBackground(.vegaPanel)
            .preferredColorScheme(.dark)
    }
}
