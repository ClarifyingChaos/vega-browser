// Licensed under GPL-3.0. See LICENSE.

import SwiftUI

extension View {
    /// A header above the rows. Not macOS 26's scroll edge bar: it draws a line under the header and cuts the top off
    /// the first heading.
    public func nookScrollHeader<Header: View>(@ViewBuilder content: () -> Header) -> some View {
        VStack(spacing: 0) {
            content()
            // Or macOS 26 draws the scrolled rows on over the header.
            self.clipped()
        }
    }
}
