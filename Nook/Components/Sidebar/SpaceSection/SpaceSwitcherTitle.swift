// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceSwitcherTitle.swift
//  Nook
//
//  A space's name row between its favorites and its pinned tabs, as in Arc. Clicking it folds the pinned tabs.
//

import SwiftUI
import NookDesign
import NookTabsCore
import NookWeb
import NookUI
import NookSettings

struct SpaceSwitcherTitle: View {
    @Environment(\.nookSidebarPalette) private var palette
    @Environment(TabsController.self) private var tabs
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) private var nookSettings
    @ObservedObject private var dragSession = NookDragSessionManager.shared
    @State private var isHovering = false

    let spaceID: UUID
    let onNewSpace: () -> Void

    private var currentSpace: SpaceRecord? {
        tabs.space(spaceID)
    }

    var body: some View {
        if let space = currentSpace {
            // Also the pin target for a space whose pinned section is empty.
            let pinned = Parent.pinned(spaceID: space.id)
            NookDropZoneHostView(zoneID: .target(pinned), manager: dragSession, onDrop: { itemID in
                tabs.pin(itemID, space: space.id, apart: false, in: windowState)
            }) {
                HStack(spacing: 0) {
                    // As in Arc: the row folds the pinned section, the ellipsis holds the space menu.
                    Button(action: { toggleCollapsed(space) }) {
                        HStack(spacing: NookDesign.Spacing.md) {
                            // FORK: as in Arc, a plain dot is not drawn; the name stands alone.
                            if showsLeadingIcon(space) {
                                leadingIcon(space)
                                    .frame(width: NookDesign.Size.favicon)
                            }
                            title(space)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if isHovering, windowState.privateTree == nil {
                        Menu {
                            SpaceTitleMenu(current: space, onNewSpace: onNewSpace)
                        } label: {
                            NookSymbol("ellipsis", size: 16)
                                .font(.system(size: NookDesign.Size.rowGlyph, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                                .contentShape(Rectangle())
                        }
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .menuIndicator(.hidden)
                        .fixedSize()
                    }
                }
                .padding(.horizontal, NookDesign.Spacing.rowPadding)
                // A tab row's height, with no fill of its own: it already sits on the space folder's ground, which
                // shows the drop (`SpaceView`).
                .frame(height: NookDesign.Tab.height)
                .contentShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
                .onHoverTracking { isHovering = $0 }
            }
        }
    }

    private func hasPinned(_ space: SpaceRecord) -> Bool {
        tabs.children(of: .pinned(spaceID: space.id)).contains { $0.pinnedApart != true }
    }

    private func toggleCollapsed(_ space: SpaceRecord) {
        guard hasPinned(space) else { return }
        withAnimation(NookDesign.Motion.standard) {
            tabs.setPinnedCollapsed(!tabs.isPinnedCollapsed(space: space.id), space: space.id)
        }
    }

    private func showsLeadingIcon(_ space: SpaceRecord) -> Bool {
        (isHovering && hasPinned(space)) || space.isAgent || !SpaceIcon.isDot(space.icon)
    }

    /// The space icon, a chevron on hover when there are pinned tabs to fold.
    @ViewBuilder
    private func leadingIcon(_ space: SpaceRecord) -> some View {
        if isHovering, hasPinned(space) {
            Image(systemName: tabs.isPinnedCollapsed(space: space.id) ? "chevron.right" : "chevron.down")
                .font(.system(size: NookDesign.Size.rowGlyph, weight: .semibold))
                .foregroundStyle(.secondary)
        } else if space.isAgent {
            Image(systemName: "sparkles").foregroundStyle(NookDesign.Surface.agentGradient)
        } else if SpaceIcon.isDot(space.icon) {
            Circle()
                .fill(palette?.mark ?? space.accentColor)
                .frame(width: NookDesign.Spacing.sm, height: NookDesign.Spacing.sm)
        } else {
            SpaceIcon(space.icon).foregroundStyle(.secondary)
        }
    }

    private func title(_ space: SpaceRecord) -> some View {
        let title = Text(space.name)
            .foregroundStyle(.secondary) // FORK: Arc's quiet gray space name
            .font(NookDesign.Font.label)
            .lineLimit(1)
            .fixedSize()
        // A name too long for the title row fades out, the way a tab row's title does.
        return ViewThatFits(in: .horizontal) {
            title
            title
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .nookTrailingFade()
        }
    }
}

/// The space's menu: switch space, other profiles' windows, new space and settings.
struct SpaceTitleMenu: View {
    @Environment(TabsController.self) private var tabs
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.openSettings) private var openSettings
    let current: SpaceRecord
    let onNewSpace: () -> Void

    var body: some View {
        ForEach(tabs.switchableSpaces(for: windowState)) { space in
            Button {
                tabs.setSpace(space.id, in: windowState)
            } label: {
                if space.id == current.id {
                    Label(space.name, nookIcon: "checkmark")
                } else {
                    Text(space.name)
                }
            }
        }
        // Other people's profiles open in their own window, as in Chrome.
        let others = windowState.isIncognito ? [] : tabs.profiles.filter { $0.id != tabs.profileID(of: windowState) }
        if !others.isEmpty {
            Divider()
            Section("Profiles") {
                ForEach(others) { profile in
                    Button("Open \(profile.name)\u{2019}s Window", nookIcon: "person.crop.circle") {
                        browserManager.openWindow(forProfile: profile.id)
                    }
                }
            }
        }
        Divider()
        Button("New Space…", nookIcon: "plus", action: onNewSpace)
        Button("Space Settings", nookIcon: "gearshape") {
            SettingsNavigation.shared.currentSettingsTab = .spaces
            openSettings()
        }
    }
}
