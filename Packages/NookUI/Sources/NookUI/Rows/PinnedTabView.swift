// Licensed under GPL-3.0. See LICENSE.
//
//  PinnedButtonView.swift
//  Nook
//
//  Created by Maciek Bagiński on 30/07/2025.
//

import SwiftUI
import NookDesign

public struct PinnedTabView<Icon: View>: View {
    var tabName: String
    var tabURL: String
    var tabIcon: Icon
    var isActive: Bool
    var isUnloaded: Bool = false
    /// The favorite's open page has left its pinned URL; hovering shows a reset button.
    var hasLeftPinnedURL: Bool = false
    var onResetToPinnedURL: () -> Void = {}
    var action: () -> Void

    @State private var isHovered: Bool = false
    @Environment(\.nookSidebarPalette) private var palette

    public init(
        tabName: String,
        tabURL: String,
        tabIcon: Icon,
        isActive: Bool,
        isUnloaded: Bool = false,
        hasLeftPinnedURL: Bool = false,
        onResetToPinnedURL: @escaping () -> Void = {},
        action: @escaping () -> Void
    ) {
        self.tabName = tabName
        self.tabURL = tabURL
        self.tabIcon = tabIcon
        self.isActive = isActive
        self.isUnloaded = isUnloaded
        self.hasLeftPinnedURL = hasLeftPinnedURL
        self.onResetToPinnedURL = onResetToPinnedURL
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            ZStack {
                NookDesign.Radius.shape(NookDesign.Tab.radius)
                    .fill(backgroundColor)
                    .animation(NookDesign.Motion.hover(isHovered), value: isHovered)
                tabIcon
                    .frame(height: NookDesign.Size.favoriteFavicon)
                    // FORK: no unloaded fade; it washed icon colors out (Dia keeps them full).
            }
            // FORK: the hover reset arrow is removed; "Reset to Pinned URL" stays in the context menu.
            .frame(maxWidth: .infinity)
            .frame(height: NookDesign.Size.favoriteTile)
            .frame(minWidth: NookDesign.Size.favoriteTile)
            .contentShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
            .modifier(TileSelection(isActive: isActive, themed: palette != nil))
        }
        // The action is a selection, safe to run on the press and again on the release.
        .buttonStyle(NookPressButtonStyle(onPress: action))
        // FORK: VoiceOver read favorites as "Globe" or nothing.
        .accessibilityLabel(tabName)
        .accessibilityValue(tabURL)
        .onHoverTracking { hovering in
            self.isHovered = hovering
        }
    }

    //MARK: - Colors
    /// Private and selected: clear, since `nookRowSelection` draws the raised surface.
    private var backgroundColor: Color {
        if let palette { return isActive ? palette.selection : isHovered ? palette.tileHover : palette.tile }
        return isActive ? .clear : (isHovered ? NookDesign.Surface.fillPressed : NookDesign.Surface.fill)
    }
}

/// A themed tile is flat: fill and border only, no blur, no shadow. Without a theme it keeps
/// the raised selection.
private struct TileSelection: ViewModifier {
    let isActive: Bool
    let themed: Bool

    func body(content: Content) -> some View {
        if themed {
            content
        } else {
            content
                .nookRowSelection(isActive, radius: NookDesign.Tab.radius)
                .nookElevation(isActive ? .raised : .flat)
        }
    }
}
