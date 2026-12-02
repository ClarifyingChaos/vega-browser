// Licensed under GPL-3.0. See LICENSE.
//
//  VegaPanel.swift
//  NookDesign
//
//  Vega's one material for what floats: the space's colour, dark or light with the view.
//

import SwiftUI

public extension Color {
    /// A panel in a space's colour, over a page or beside the icon sidebar.
    static func spacePanel(_ accent: Color, dark: Bool) -> Color {
        accent.tone(.surface, dark ? 17 : 94)
    }
}

public extension EnvironmentValues {
    /// The colour of the space a window shows; nil above any window or panel.
    @Entry var vegaSpaceAccent: Color? = nil
}

public struct VegaPanelStyle: ShapeStyle {
    public func resolve(in environment: EnvironmentValues) -> Color {
        .spacePanel(environment.vegaSpaceAccent ?? VegaTheme.shared.accent, dark: environment.colorScheme == .dark)
    }
}

public extension ShapeStyle where Self == VegaPanelStyle {
    static var vegaPanel: VegaPanelStyle { VegaPanelStyle() }
}
