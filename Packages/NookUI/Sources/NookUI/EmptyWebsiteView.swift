// Licensed under GPL-3.0. See LICENSE.
//
//  EmptyWebsiteView.swift
//  Nook
//
//  Created by Maciek Bagiński on 28/07/2025.
//

import SwiftUI
import NookDesign
import NookWeb

public struct EmptyWebsiteView: View {
    @Environment(\.colorScheme) var colorScheme
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(WindowRegistry.self) var windowRegistry
    @Environment(TabsController.self) private var tabs
    @Environment(\.tabActions) private var actions

    public init() {}

    public var body: some View {
        GeometryReader { proxy in
            ZStack {
                // Match the container background so this reads as chrome, not webview content.
                // The window's own space, as its chrome: the shared accent follows only the active window.
                let space = windowState.spaceID.flatMap { tabs.space($0) }
                let accent = windowState.isIncognito ? NookDesign.Surface.incognitoAccent : (space?.accentColor ?? actions?.accentColor ?? .accentColor)
                let isActive = windowRegistry.activeWindowId == windowState.id

                let theme = windowState.isIncognito ? nil : windowState.spaceDraftTheme ?? space?.theme
                let vivid = !windowState.isIncognito && space?.isAgent != true
                SpaceChromeBackground(theme: theme, accent: accent, isActive: isActive, vivid: vivid)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
                    .nookElevation(.raised)
                    .animation(NookDesign.Motion.standard, value: isActive)
                    .animation(NookDesign.Motion.spaceBlend, value: accent)

                VStack(spacing: 16) {
                    Image(systemName: "moon.stars")
                        .font(NookDesign.Font.display)
                        .blendMode(.overlay)

                    Text("Ah, peace.")
                        .font(NookDesign.Font.title)
                        .foregroundColor(colorScheme == .dark || !windowState.isIncognito ? .white.opacity(0.8) : .black.opacity(0.6))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
