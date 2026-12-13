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
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var windowState
    @ObservedObject private var dragSession = NookDragSessionManager.shared

    let spaceID: UUID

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
                // As in Arc, the row folds the pinned section. The folder's right-click menu is `SpaceView`'s.
                Button(action: { toggleCollapsed(space) }) {
                    HStack(spacing: NookDesign.Tab.iconInset) {
                        // FORK: as in Arc, a plain dot is not drawn; the name stands alone.
                        if showsLeadingIcon(space) {
                            leadingIcon(space)
                                .frame(width: NookDesign.Size.favicon)
                        }
                        title(space)
                    }
                    .padding(.leading, NookDesign.Tab.iconInset)
                    .padding(.trailing, NookDesign.Tab.textInset)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // A tab row's height, with no fill of its own: it already sits on the space folder's ground, which
                    // shows the drop (`SpaceView`).
                    .frame(height: NookDesign.Tab.height)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(hasPinned(space) ? (tabs.isPinnedCollapsed(space: space.id) ? "Closed" : "Open") : "")
                .contentShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
            }
        }
    }

    private func hasPinned(_ space: SpaceRecord) -> Bool {
        tabs.children(of: .pinned(spaceID: space.id)).contains { $0.pinnedApart != true }
    }

    private func toggleCollapsed(_ space: SpaceRecord) {
        guard hasPinned(space) else { return }
        // As fast as its rows move, or the folder's ground trails behind them.
        withAnimation(NookDesign.Motion.tabClose) {
            tabs.setPinnedCollapsed(!tabs.isPinnedCollapsed(space: space.id), space: space.id)
        }
    }

    private func showsLeadingIcon(_ space: SpaceRecord) -> Bool {
        space.isAgent || !SpaceIcon.isDot(space.icon)
    }

    /// The space's icon. No fold arrow on hover: it pushed the name aside.
    @ViewBuilder
    private func leadingIcon(_ space: SpaceRecord) -> some View {
        if space.isAgent {
            Image(systemName: "sparkles").foregroundStyle(NookDesign.Surface.agentGradient)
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

/// A space folder's right-click menu: a folder in it, then the space's own menu.
struct SpaceFolderMenu: View {
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var windowState
    let spaceID: UUID
    let onNewSpace: () -> Void

    var body: some View {
        let parent = Parent.pinned(spaceID: spaceID)
        Button {
            tabs.setPinnedCollapsed(false, space: spaceID)
            // After what is in the space folder, not what is pinned below it.
            tabs.createFolderForRename(in: parent, after: tabs.children(of: parent).last { $0.pinnedApart != true }?.id)
        } label: {
            Label("New Folder", nookIcon: "folder.badge.plus")
        }
        if windowState.privateTree == nil, let space = tabs.space(spaceID) {
            VegaMenuDivider()
            spaceLockItems(space)
            VegaMenuDivider()
            SpaceTitleMenu(current: space, onNewSpace: onNewSpace)
        }
    }

    @ViewBuilder
    private func spaceLockItems(_ space: SpaceRecord) -> some View {
        let lock = SpaceLock.shared
        if lock.isLocked(space.id) {
            Button("Unlock", nookIcon: "lock.open") { Task { await lock.unlock(space.id, name: space.name) } }
        } else if lock.hasLock(space.id) {
            Button("Lock Now", nookIcon: "lock") { lock.lockNow(space.id) }
            Button("Remove Lock", nookIcon: "lock.open") { lock.remove(space.id) }
        } else if !space.isAgent {
            Button("Lock with Touch ID", nookIcon: "lock") { lock.add(space.id) }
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
            Toggle(space.name, isOn: Binding(get: { space.id == current.id },
                                             set: { _ in tabs.setSpace(space.id, in: windowState) }))
        }
        // Other people's profiles open in their own window, as in Chrome.
        let others = windowState.isIncognito ? [] : tabs.profiles.filter { $0.id != tabs.profileID(of: windowState) }
        if !others.isEmpty {
            VegaMenuDivider()
            VegaMenuSection("Profiles") {
                ForEach(others) { profile in
                    Button("Open \(profile.name)\u{2019}s Window", nookIcon: "person.crop.circle") {
                        browserManager.openWindow(forProfile: profile.id)
                    }
                }
            }
        }
        VegaMenuDivider()
        Button("New Space…", nookIcon: "plus", action: onNewSpace)
        Button("Space Settings", nookIcon: "gearshape") {
            SettingsNavigation.shared.currentSettingsTab = .spaces
            openSettings()
        }
        .vegaShortcut("customize_space_gradient")
    }
}
