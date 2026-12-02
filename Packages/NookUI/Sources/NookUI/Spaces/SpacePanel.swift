// Licensed under GPL-3.0. See LICENSE.

import SwiftUI
import NookDesign

extension View {
    /// A view opened beside the sidebar takes none of the sidebar's own words.
    public func panelContent() -> some View {
        environment(\.nookSidebarPalette, nil)
            .foregroundStyle(Color.primary)
    }

    /// A popover's content on its space's colour, as every view opened beside the icon sidebar is.
    public func spacePopover() -> some View {
        panelContent()
            .presentationBackground(.vegaPanel)
    }
}
