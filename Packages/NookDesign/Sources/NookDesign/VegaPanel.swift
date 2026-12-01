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
        accent.mix(with: Color(white: dark ? 0.09 : 0.97), by: dark ? 0.66 : 0.82)
    }
}

public extension EnvironmentValues {
    /// The colour of the space a window shows; nil above any window or panel.
    @Entry var vegaSpaceAccent: Color? = nil
    /// A browser window's sidebar colour: what floats over that window is drawn in it, with white words.
    @Entry var vegaGround: Color? = nil
}

public struct VegaPanelStyle: ShapeStyle {
    public func resolve(in environment: EnvironmentValues) -> Color {
        environment.vegaGround
            ?? .spacePanel(environment.vegaSpaceAccent ?? VegaTheme.shared.accent, dark: environment.colorScheme == .dark)
    }
}

private struct OnVegaPanel: ViewModifier {
    @Environment(\.vegaGround) private var ground

    func body(content: Content) -> some View {
        content.transformEnvironment(\.colorScheme) { if ground != nil { $0 = .dark } }
    }
}

public extension View {
    /// Words and controls on `.vegaPanel`: light ones wherever the panel is the sidebar's colour.
    func vegaOnPanel() -> some View { modifier(OnVegaPanel()) }
}

public extension ShapeStyle where Self == VegaPanelStyle {
    static var vegaPanel: VegaPanelStyle { VegaPanelStyle() }
}
