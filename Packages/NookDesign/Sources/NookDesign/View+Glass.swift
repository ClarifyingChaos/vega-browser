// Licensed under GPL-3.0. See LICENSE.
//
//  View+Glass.swift
//  NookDesign
//
//  A panel floating over the window.
//

import SwiftUI

public extension View {
    /// A floating panel on Vega's surface, casting a shadow. `tint` lies over it, as a darker flyout wants.
    func nookGlassSurface<S: InsettableShape>(in shape: S, tint: Color? = nil) -> some View {
        vegaOnPanel()
            .background { if let tint { shape.fill(tint) } }
            .background(shape.fill(.vegaPanel))
            .overlay(shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: NookDesign.Size.hairlineWidth))
            .nookElevation(.floating)
    }
}
