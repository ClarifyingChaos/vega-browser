// Licensed under GPL-3.0. See LICENSE.
//
//  SpacesListItem.swift
//  Nook
//
//  Created by Maciek Bagiński on 04/08/2025.
//  Refactored by Aether on 15/11/2025.
//

import SwiftUI
import NookDesign
import NookTabsCore
import NookWeb

struct SpacesListItem: View {
    @Environment(\.nookSidebarPalette) private var palette
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var windowState

    let space: SpaceRecord
    let isActive: Bool
    let selection: Double
    let isFaded: Bool
    /// Draw a plain dot whatever the icon; the Agent space keeps its mark.
    let forceDot: Bool

    private let dotSize: CGFloat = NookDesign.Spacing.sm
    private let activeDotSize: CGFloat = NookDesign.Spacing.md
    private let buttonSize: CGFloat

    init(
        space: SpaceRecord,
        isActive: Bool,
        selection: Double? = nil,
        isFaded: Bool,
        buttonSize: CGFloat = NookDesign.Spacing.xxl,
        forceDot: Bool = false
    ) {
        self.forceDot = forceDot
        self.space = space
        self.isActive = isActive
        self.selection = selection ?? (isActive ? 1 : 0)
        self.isFaded = isFaded
        self.buttonSize = buttonSize
    }

    var body: some View {
        Button {
            guard windowState.spaceID != space.id else { return }
            Haptics.alignment()
            withAnimation(NookDesign.Motion.standard) {
                tabs.setSpace(space.id, in: windowState)
            }
        } label: {
            spaceDot
        }
        .labelStyle(.iconOnly)
        .buttonStyle(NookIconButtonStyle(size: buttonSize))
        .layoutPriority(isActive ? 1 : 0)
        .opacity(isFaded ? 0.3 : 1.0)
        .accessibilityLabel(space.name)
        .vegaHelp(space.name, atOnce: true)
        .spaceMenu(space)
    }

    // MARK: - Dot

    @ViewBuilder
    private var spaceDot: some View {
        if space.isAgent {
            Image(systemName: "sparkles")
                .font(.system(size: NookDesign.Size.spaceIcon, weight: .semibold))
                .foregroundStyle(NookDesign.Surface.agentGradient)
                .opacity(NookDesign.Surface.agentIconInactiveOpacity + (1 - NookDesign.Surface.agentIconInactiveOpacity) * selection)
                .animation(NookDesign.Motion.standard, value: isActive)
        } else if forceDot || SpaceIcon.isDot(space.icon) {
            plainDot
        } else {
            SpaceIcon(space.icon)
                .foregroundStyle(isActive ? Color.primary : Color.secondary)
        }
    }

    private var plainDot: some View {
        let size = dotSize + (activeDotSize - dotSize) * selection
        return Circle()
            .fill((palette?.mark ?? space.accentColor).opacity(0.45 + 0.55 * selection))
            .frame(width: size, height: size)
            .animation(NookDesign.Motion.standard, value: isActive)
    }
}

extension View {
    /// A space's right-click menu with the pickers it opens: the full sidebar's dot and the icon sidebar's cell. As a button,
    /// what it wraps opens the same menu on a click (the Library's ⋯).
    public func spaceMenu(_ space: SpaceRecord, asButton: Bool = false) -> some View { modifier(SpaceMenu(space: space, asButton: asButton)) }
}

private struct SpaceMenu: ViewModifier {
    let space: SpaceRecord
    let asButton: Bool
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.tabActions) private var actions
    @State private var showThemePicker = false
    @State private var showsIconPicker = false

    func body(content: Content) -> some View {
        Group {
            if asButton {
                VegaMenu { items } label: { content }
                    .buttonStyle(.plain)
                    .accessibilityLabel("More for \(space.name)")
            } else {
                content.vegaContextMenu { items }
            }
        }
            .vegaPopover(isPresented: $showThemePicker, arrowEdge: .top) {
                SpaceThemeEditor(space: space)
                    .environment(tabs)
            }
            .vegaPopover(isPresented: $showsIconPicker) {
                SpaceIconPicker(icon: Binding(
                    get: { tabs.space(space.id)?.icon ?? space.icon },
                    set: { tabs.updateSpace(space.id, name: nil, icon: $0, accentHex: nil) }
                ), onSelect: { showsIconPicker = false })
            }
    }

    @ViewBuilder private var items: some View {
                if !space.isAgent {
                    Button("Change Icon or Emoji…", systemImage: "face.smiling") {
                        DispatchQueue.main.async { showsIconPicker = true }
                    }
                    VegaMenuDivider()
                }
                SpaceContextMenu(
                    space: space,
                    onEditThemeColor: { showThemePicker = true },
                    canDelete: tabs.switchableSpaces(for: windowState).count > 1,
                    onOpenSettings: { actions?.openSpaceSettings() },
                    onDeleteSpace: { tabs.deleteSpace(space.id) }
                )
                .environment(tabs)
                .environment(\.tabActions, actions)
    }
}
