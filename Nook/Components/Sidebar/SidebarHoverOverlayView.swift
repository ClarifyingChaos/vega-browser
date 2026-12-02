// Licensed under GPL-3.0. See LICENSE.
//
//  SidebarHoverOverlayView.swift
//  Nook
//
//  Created by Jonathan Caudill on 2025-09-13.
//

import SwiftUI
import AppKit
import NookDesign
import NookTabsCore
import NookWeb
import NookUI
import NookSettings

struct SidebarHoverOverlayView: View {
    @Environment(\.windowButtonsAway) private var buttonsAway
    @Environment(\.menuBarCover) private var menuBarCover
    @EnvironmentObject var browserManager: BrowserManager
    @EnvironmentObject var hoverManager: HoverSidebarManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(CommandPalette.self) private var commandPalette
    @Environment(\.nookSettings) var nookSettings

    private let cornerRadius: CGFloat = NookDesign.Tab.panelRadius
    private let horizontalInset: CGFloat = NookDesign.Spacing.md
    private let verticalInset: CGFloat = NookDesign.Spacing.md

    var body: some View {
        // Only render overlay plumbing when the real sidebar is collapsed
        if !windowState.isSidebarVisible {
            ZStack(alignment: nookSettings.sidebarPosition == .left ? .leading : .trailing) {
                // Edge hover hotspot
                Color.clear
                    .frame(width: hoverManager.triggerWidth)
                    .contentShape(Rectangle())
                    .onHoverTracking { isIn in
                        if isIn && !windowState.isSidebarVisible {
                            withAnimation(NookDesign.Motion.floatIn) {
                                hoverManager.isOverlayVisible = true
                            }
                        }
                        NSCursor.arrow.set()
                    }

                if hoverManager.isOverlayVisible {
                    SpacesSideBarView()
                        .frame(width: windowState.shownSidebarWidth(nookSettings))
                        .environmentObject(browserManager)
                        .environment(windowState)
                        .environment(commandPalette)
                        .environmentObject(browserManager.gradientColorManager)
                        .frame(maxHeight: .infinity)
                        // Clip the floating surface, not descendants: the expanded address
                        // panel is anchored here but deliberately extends over the page.
                        // FORK: the floating sidebar sits over the page, so it is a solid panel in the space's colour
                        // with a bright edge: through glass, its names got lost in whatever lay behind.
                        .modifier(FloatingSidebarSurface(theme: overlayChrome, accent: overlayAccent, radius: cornerRadius))
                        // The system's buttons ride into the panel (WindowView); Vega's have to be part of it, or
                        // the panel covers them.
                        .windowButtons(nookSettings.windowButtonStyle, stacked: windowState.showsIconSidebar(nookSettings),
                                       onRight: nookSettings.sidebarPosition == .right,
                                       shown: (windowState.showsIconSidebar(nookSettings) || nookSettings.sidebarPosition == .right
                                               || windowState.window?.styleMask.contains(.fullScreen) == true
                                               || nookSettings.windowButtonStyle != .standard)
                                           && !buttonsAway)
                        // A full screen window's menu bar pushes the whole panel down, not what is inside it.
                        .environment(\.menuBarCover, 0)
                        .nookElevation(.floating)
                        .alwaysArrowCursor()
                        .padding(nookSettings.sidebarPosition == .left ? .leading : .trailing, horizontalInset)
                        .padding(.top, verticalInset + menuBarCover)
                        .padding(.bottom, verticalInset)
                        .transition(
                            .move(edge: nookSettings.sidebarPosition == .left ? .leading : .trailing)
                                .combined(with: .opacity)
                        )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: nookSettings.sidebarPosition == .left ? .topLeading : .topTrailing)
            // Container remains passive; only overlay/hotspot intercept
        }
    }

    private var overlayChrome: SpaceTheme? {
        guard !windowState.isIncognito, let spaceID = windowState.spaceID else { return nil }
        return browserManager.tabs.space(spaceID)?.chromeTheme
    }

    private var overlayAccent: Color {
        windowState.isIncognito ? SpaceGradient.incognito.primaryColor : browserManager.gradientColorManager.accentColor
    }
}

private struct FloatingSidebarSurface: ViewModifier {
    /// Nil in a private window and the Agent space.
    let theme: SpaceTheme?
    let accent: Color
    let radius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = NookDesign.Radius.shape(radius)
        content
            .background {
                Group {
                    if theme != nil { SpaceChromeBackground(theme: theme, accent: accent, isActive: true, blursBehind: false) }
                    else { Color.spacePanel(accent, dark: colorScheme == .dark) }
                }
                .clipShape(shape)
                .nookElevation(.dialog)
            }
            .overlay(shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                .allowsHitTesting(false))
    }
}
