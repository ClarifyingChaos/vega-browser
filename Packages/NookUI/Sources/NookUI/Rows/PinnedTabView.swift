// Licensed under GPL-3.0. See LICENSE.
//
//  PinnedButtonView.swift
//  Nook
//
//  Created by Maciek Bagiński on 30/07/2025.
//

import SwiftUI
import NookDesign
import NookSettings
import NookTabsCore
import NookWeb

public struct PinnedTabView<Icon: View>: View {
    var tabName: String
    var tabURL: String
    var tabIcon: Icon
    var isActive: Bool
    var isUnloaded: Bool = false
    /// The favorite's open page has left its pinned URL; hovering shows a reset button.
    var hasLeftPinnedURL: Bool = false
    var onResetToPinnedURL: () -> Void = {}
    /// The unread count the site shows in its title, drawn in the corner.
    var badge: Int? = nil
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
        badge: Int? = nil,
        action: @escaping () -> Void
    ) {
        self.badge = badge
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
                    .overlay { if isActive, let palette { NookDesign.Radius.shape(NookDesign.Tab.radius).strokeBorder(palette.ink.opacity(0.35), lineWidth: 1) } }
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
            .unreadBadge(badge)
        }
        // The action is a selection, safe to run on the press and again on the release.
        .buttonStyle(NookPressButtonStyle(onPress: action))
        // FORK: VoiceOver read favorites as "Globe" or nothing.
        .accessibilityLabel(tabName)
        .accessibilityValue(badge.map { "\($0) unread" } ?? tabURL)
        .onHoverTracking { hovering in
            self.isHovered = hovering
        }
    }

    //MARK: - Colors
    /// Private and selected: clear, since `nookRowSelection` draws the raised surface.
    private var backgroundColor: Color {
        if let palette { return isActive ? palette.chosenTile : isHovered ? palette.tileHover : palette.tile }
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

public extension View {
    /// The unread count a site shows in its title, in the tile's corner.
    func unreadBadge(_ count: Int?) -> some View { modifier(UnreadBadge(count: count)) }
}

/// In the space's own accent, which is chosen to stand out on its sidebar; on the plain sidebar, in the text colour.
private struct UnreadBadge: ViewModifier {
    let count: Int?
    @Environment(\.nookSidebarPalette) private var palette

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                if let count {
                    label(count)
                        // Inside the corner: the tile is hosted in a view that cuts off what hangs out of it.
                        .padding(NookDesign.Spacing.xs)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(NookDesign.Motion.fastSpatial, value: count)
    }

    @ViewBuilder
    private func label(_ count: Int) -> some View {
        let text = Text(count > 99 ? "99+" : "\(count)")
            .font(NookDesign.Font.micro).monospacedDigit()
            .padding(.horizontal, NookDesign.Spacing.xs)
            .frame(minWidth: 16, minHeight: 16)
        if let palette {
            // The accent is light on a dark sidebar and dark on a light one.
            text.foregroundStyle(palette.backdrop.upperBound < 0.4 ? Color(white: 0.1) : .white)
                .background(palette.mark, in: Capsule())
        } else {
            text.foregroundStyle(.background).background(.primary, in: Capsule())
        }
    }
}

public extension TabsController {
    /// The unread count a favorite's page shows in its title, unless turned off for its site.
    func unreadCount(for item: Item) -> Int? {
        guard SitePreferences.shared.prefs(for: item.url?.host).unreadBadge != false else { return nil }
        return TidyTitles.unreadCount(in: session(for: item.id)?.title ?? "")
    }
}
