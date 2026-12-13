// Licensed under GPL-3.0. See LICENSE.
//
//  TabContextMenu.swift
//  Nook
//
//  Created by Bain Gurley on 2026-09-14.
//

import SwiftUI
import NookTabsCore
import NookWeb
import NookSettings

/// Which view shows the tab. The item's section (favorites, pinned, tabs) comes from the tree.
public enum TabMenuContext {
    /// A row in the sidebar outline.
    case sidebar
    /// A favorites tile.
    case favorite
    /// One half of the split row.
    case split
}

/// The one context menu every sidebar tab row and favorites tile uses.
public struct TabContextMenu: View {
    let itemID: UUID
    let context: TabMenuContext

    @Environment(BrowserWindowState.self) private var windowState: BrowserWindowState?
    @Environment(\.tabActions) private var actions

    @Environment(TabsController.self) private var tabs

    public init(
        itemID: UUID,
        context: TabMenuContext
    ) {
        self.itemID = itemID
        self.context = context
    }

    /// A key hint beside a row is true only for the tab those keys act on: the window's selected one.
    private var isSelected: Bool { windowState?.selectedItemID == itemID }

    public var body: some View {
        if let windowState, context == .sidebar, case let group = tabs.selectedItems(in: windowState), group.contains(itemID) {
            groupMenu(group, in: windowState)
        } else if let item = tabs.item(itemID) {
            let section = tabs.section(of: itemID)
            Group {
                if let windowState, let split = windowState.split,
                   split.leftItemID == itemID || split.rightItemID == itemID {
                    Button {
                        actions?.separateSplit(in: windowState)
                    } label: {
                        Label("Separate Tabs", systemImage: "rectangle.split.2x1.slash")
                    }
                    VegaMenuDivider()
                }
                placementSection(item, section: section)
                VegaMenuDivider()
                editSection(item, section: section)
                VegaMenuDivider()
                stateSection(item)
                VegaMenuDivider()
                closeSection(item, section: section)
            }
        }
    }

    // MARK: - Multi-selection

    /// The menu for a row inside a selection of two or more; each action clears the selection.
    @ViewBuilder
    private func groupMenu(_ group: [UUID], in windowState: BrowserWindowState) -> some View {
        let n = group.count
        let spaceID = tabs.spaceID(of: itemID) ?? windowState.spaceID
        let unpinned = group.filter { if case .pinned = tabs.section(of: $0) { false } else { true } }
        let allPinned = group.allSatisfy { if case .pinned = tabs.section(of: $0) { true } else { false } }
        if actions?.supportsMultipleWindows == true, n == 2 {
            Button {
                windowState.multiSelection.clear()
                // A split already open would take one of the two into it instead.
                if windowState.split != nil { actions?.separateSplit(in: windowState) }
                tabs.select(group[0], in: windowState)
                actions?.enterSplit(with: group[1], placeOnRight: true, in: windowState)
            } label: {
                Label("Open 2 Tabs in Split View", nookIcon: "rectangle.split.2x1")
            }
        }
        if allPinned {
            Button {
                windowState.multiSelection.clear()
                tabs.unpin(group)
            } label: {
                Label("Unpin \(n) Tabs", nookIcon: "pin.slash")
            }
        } else if let spaceID {
            Button {
                windowState.multiSelection.clear()
                tabs.pin(unpinned, to: .pinned(spaceID: spaceID))
            } label: {
                Label("Pin \(unpinned.count) Tabs to Space", nookIcon: "pin")
            }
            Button {
                windowState.multiSelection.clear()
                tabs.drop(itemID, in: nil, apart: nil) {
                    tabs.pin(unpinned, to: .pinned(spaceID: spaceID))
                    tabs.setPinnedApart(unpinned, true)
                }
            } label: {
                Label("Pin \(unpinned.count) Tabs", nookIcon: "pin")
            }
        }

        let spaces = tabs.spaces(visibleIn: windowState).filter { $0.id != tabs.agentSpaceID }
        if spaces.count > 1 {
            VegaMenu {
                ForEach(spaces) { space in
                    Button(space.name) {
                        windowState.multiSelection.clear()
                        tabs.move(group, to: .tabs(spaceID: space.id), after: nil)
                    }
                    .disabled(group.allSatisfy { tabs.spaceID(of: $0) == space.id })
                }
            } label: {
                Label("Move \(n) Tabs to Space", systemImage: "arrow.right.square")
            }
        }

        Button {
            if let folder = tabs.createFolder(title: "New Folder", holding: group) {
                windowState.multiSelection.clear()
                SidebarRenameState.shared.itemID = folder
            }
        } label: {
            Label("New Folder with \(n) Tabs", nookIcon: "folder.badge.plus")
        }

        Button {
            windowState.multiSelection.clear()
            let links = group.compactMap { tabs.item($0).flatMap(tabs.currentURL(for:))?.absoluteString }
            actions?.copyToPasteboard(links.joined(separator: "\n"))
        } label: {
            Label("Copy \(n) Links", nookIcon: "link")
        }

        VegaMenuDivider()

        Button(role: .destructive) {
            windowState.multiSelection.clear()
            tabs.close(group)
        } label: {
            Label("Close \(n) Tabs", nookIcon: "xmark")
        }
    }

    private var spaceID: UUID? {
        tabs.spaceID(of: itemID) ?? windowState?.spaceID
    }

    // MARK: - Section 1: Placement

    @ViewBuilder
    private func placementSection(_ item: Item, section: Parent?) -> some View {
        if case .tabs = section, let spaceID {
            Button {
                tabs.pin(itemID, to: .pinned(spaceID: spaceID))
            } label: {
                Label("Pin to Space", nookIcon: "pin")
            }
            .vegaShortcut(isSelected ? "toggle_pin_tab" : nil)
            // Below the space folder, on its own.
            Button {
                tabs.pin(itemID, space: spaceID, apart: true, in: windowState)
            } label: {
                Label("Pin", nookIcon: "pin")
            }
        }

        if case .pinned = section {
            Button {
                tabs.unpin(itemID)
            } label: {
                Label("Unpin from Space", nookIcon: "pin.slash")
            }
            .vegaShortcut(isSelected ? "toggle_pin_tab" : nil)
        }

        if case .favorites = section {
            Button {
                tabs.unpin(itemID)
            } label: {
                Label("Remove from Favorites", systemImage: "star.slash")
            }
        } else if let spaceID = tabs.spaceID(of: itemID) {
            Button {
                tabs.pin(itemID, to: .favorites(spaceID: spaceID))
            } label: {
                Label("Add to Favorites", nookIcon: "star")
            }
        }

        // The left page becomes the favorite and keeps the right one's address.
        if context == .split, let split = windowState?.split, let spaceID,
           let partner = tabs.item(split.rightItemID).flatMap({ tabs.currentURL(for: $0) }) {
            Button {
                tabs.addSplitToFavorites(split.leftItemID, partner: partner, in: spaceID)
            } label: {
                Label("Add Split to Favorites", nookIcon: "rectangle.split.2x1")
            }
        }
        if context == .favorite, item.splitURL != nil {
            Button {
                tabs.removeSplit(fromFavorite: itemID)
            } label: {
                Label("Open Without Split", nookIcon: "rectangle")
            }
        }

        if context != .favorite, let spaceID {
            addToFolderMenu(item, spaceID: spaceID)

            Button {
                tabs.createFolderForRename(in: item.parent, after: itemID)
            } label: {
                Label("New Folder", nookIcon: "folder.badge.plus")
            }
        }

        if context != .favorite {
            moveToSpaceMenu
        } else {
            favoriteToSpaceMenus
            if let host = item.url?.host {
                Toggle("Show Unread Count", isOn: Binding(
                    get: { SitePreferences.shared.prefs(for: host).unreadBadge != false },
                    set: { on in SitePreferences.shared.update(host) { $0.unreadBadge = on ? nil : false } }))
            }
        }
    }

    /// Favorites belong to a space: these carry one, or all of them, to another space.
    @ViewBuilder
    private var favoriteToSpaceMenus: some View {
        let current = tabs.spaceID(of: itemID)
        let others = tabs.spaces(visibleIn: windowState).filter { $0.id != current }
        if !others.isEmpty, let current {
            VegaMenu {
                ForEach(others) { space in
                    Button(space.name) {
                        tabs.move(itemID, to: .favorites(spaceID: space.id), after: tabs.favorites(of: space.id).last?.id)
                    }
                }
            } label: {
                Label("Move to Space", systemImage: "arrow.right.square")
            }
            VegaMenu {
                ForEach(others) { space in
                    Button(space.name) { tabs.copy(itemID, to: .favorites(spaceID: space.id)) }
                }
            } label: {
                Label("Copy to Space", nookIcon: "plus.square.on.square")
            }
            VegaMenu {
                ForEach(others) { space in
                    Button(space.name) { copyAllFavorites(from: current, to: space.id) }
                }
            } label: {
                Label("Copy All Favorites to Space", nookIcon: "star")
            }
        }
    }

    /// Copies every favorite of `source` into `target`, skipping addresses `target` already has.
    private func copyAllFavorites(from source: UUID, to target: UUID) {
        var have = Set(tabs.favorites(of: target).compactMap { $0.url?.absoluteString })
        for favorite in tabs.favorites(of: source) {
            guard let url = favorite.url?.absoluteString, have.insert(url).inserted else { continue }
            tabs.copy(favorite.id, to: .favorites(spaceID: target))
        }
    }

    @ViewBuilder
    private func addToFolderMenu(_ item: Item, spaceID: UUID) -> some View {
        let folders = tabs.folders(inSpace: spaceID)
        if !folders.isEmpty {
            VegaMenu {
                ForEach(folders, id: \.item.id) { folder in
                    Button {
                        tabs.move(itemID, to: .folder(itemID: folder.item.id), after: tabs.children(of: .folder(itemID: folder.item.id)).last?.id)
                    } label: {
                        Label(String(repeating: "   ", count: folder.depth) + folder.item.displayTitle, systemImage: "folder.fill")
                    }
                    .disabled(item.parent == .folder(itemID: folder.item.id))
                }
            } label: {
                Label("Add to Folder", nookIcon: "folder.badge.plus")
            }
        }
    }

    @ViewBuilder
    private var moveToSpaceMenu: some View {
        let current = tabs.spaceID(of: itemID)
        let spaces = tabs.spaces(visibleIn: windowState)
        if spaces.count > 1 {
            VegaMenu {
                ForEach(spaces) { space in
                    Button {
                        tabs.move(itemID, to: .tabs(spaceID: space.id), after: nil)
                    } label: {
                        Text(space.name)
                    }
                    .disabled(space.id == current)
                }
            } label: {
                Label("Move to Space", systemImage: "arrow.right.square")
            }
        }
    }

    // MARK: - Section 2: Edit

    @ViewBuilder
    private func editSection(_ item: Item, section: Parent?) -> some View {
        // Rename needs the row's inline text field, which only outline rows render.
        if context == .sidebar {
            Button {
                SidebarRenameState.shared.itemID = itemID
            } label: {
                Label("Rename", nookIcon: "pencil")
            }
        }

        if let custom = item.customTitle, !custom.isEmpty {
            Button {
                tabs.rename(itemID, nil)
            } label: {
                Label("Reset Tab Name", nookIcon: "arrow.uturn.backward")
            }
        }

        Button {
            guard let windowState else { return }
            tabs.duplicate(itemID, in: windowState)
        } label: {
            Label("Duplicate", nookIcon: "plus.square.on.square")
        }
        .vegaShortcut(isSelected ? "duplicate_tab" : nil)

        if let url = tabs.currentURL(for: item) {
            Button {
                actions?.copyToPasteboard(url.absoluteString)
            } label: {
                Label("Copy Link", nookIcon: "link")
            }
            .vegaShortcut(isSelected ? "copy_current_url" : nil)

            Button {
                let title = tabs.title(for: item)
                    .replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
                actions?.copyToPasteboard("[\(title)](\(url.absoluteString))")
            } label: {
                Label("Copy Link as Markdown", nookIcon: "link")
            }

            Button {
                actions?.share(url)
            } label: {
                Label("Share", nookIcon: "square.and.arrow.up")
            }
        }

        // The tab in view too: it then pairs with the one used before it.
        if actions?.supportsMultipleWindows == true,
           context != .split, let windowState, let selected = tabs.selectedItemID(in: windowState),
           windowState.split.map({ $0.leftItemID != itemID && $0.rightItemID != itemID }) ?? true,
           selected != itemID || tabs.displayOrder(in: windowState).contains(where: { $0 != itemID }) {
            VegaMenu {
                Button {
                    actions?.enterSplit(with: itemID, placeOnRight: true, in: windowState)
                } label: {
                    Label("Right", systemImage: "rectangle.righthalf.filled")
                }

                Button {
                    actions?.enterSplit(with: itemID, placeOnRight: false, in: windowState)
                } label: {
                    Label("Left", systemImage: "rectangle.lefthalf.filled")
                }
            } label: {
                Label("Open in Split View", nookIcon: "rectangle.split.2x1")
            }
        }

        if tabs.isSynced(itemID) {
            if tabs.hasLeftHome(itemID) {
                Button {
                    tabs.resetToHome(itemID)
                } label: {
                    Label("Reset to Pinned URL", nookIcon: "arrow.counterclockwise")
                }

                Button {
                    tabs.setHomeToCurrent(itemID)
                } label: {
                    Label("Replace Pinned URL with Current", nookIcon: "pin")
                }
            }

            Button {
                editHomeURL(item)
            } label: {
                Label("Edit Pinned URL", systemImage: "link.badge.plus")
            }
        }
    }

    private func editHomeURL(_ item: Item) {
        guard let home = item.url else { return }
        actions?.editPinnedURL(url: home, title: tabs.title(for: item)) { newURL in
            tabs.setHome(itemID, url: newURL)
            tabs.resetToHome(itemID)
        }
    }

    // MARK: - Section 3: State

    @ViewBuilder
    private func stateSection(_ item: Item) -> some View {
        let session = tabs.session(for: itemID)
        if let session, session.hasAudioContent || session.isAudioMuted {
            Button {
                session.toggleMute()
            } label: {
                Label(
                    session.isAudioMuted ? "Unmute" : "Mute",
                    systemImage: session.isAudioMuted ? "speaker.wave.2" : "speaker.slash"
                )
            }
            .vegaShortcut(isSelected ? "mute_unmute_audio" : nil)
        }

        if tabs.canKeepAwake(itemID) {
            Toggle("Keep Loaded", isOn: Binding(
                get: { tabs.keepsAwake(itemID) }, set: { tabs.setKeepAwake($0, for: itemID) }))
        }

        Button {
            tabs.unload(itemID)
        } label: {
            Label("Unload Tab", systemImage: "moon.zzz")
        }
        .disabled(session?.isUnloaded ?? true)

        Button {
            tabs.unloadAllHidden()
        } label: {
            Label("Unload All Inactive Tabs", systemImage: "moon.zzz.fill")
        }
    }

    // MARK: - Section 4: Close

    @ViewBuilder
    private func closeSection(_ item: Item, section: Parent?) -> some View {
        Button(role: .destructive) {
            tabs.close(itemID)
        } label: {
            Label("Close Tab", nookIcon: "xmark")
        }
        .keyboardShortcut("w", modifiers: .command)
        .vegaShortcut(isSelected ? "close_tab" : nil)

        if case .pinned = section {
            Button(role: .destructive) {
                tabs.remove(itemID)
            } label: {
                Label("Remove from Space", nookIcon: "trash")
            }
        }

        // Close others / below apply to the tabs section, where closing removes items. Each
        // closed tab takes its trail with it; this tab's own children stay.
        if context == .sidebar, case .tabs = section {
            let siblings = tabs.children(of: item.parent).filter { !$0.isFolder }
            if siblings.contains(where: { $0.id != itemID }) {
                Button {
                    siblings.map(\.id).filter { $0 != itemID }.forEach(tabs.remove)
                } label: {
                    Label("Close Other Tabs", systemImage: "xmark.circle")
                }
            }

            if let position = siblings.firstIndex(where: { $0.id == itemID }), position > 0 {
                Button {
                    siblings[..<position].map(\.id).forEach(tabs.remove)
                } label: {
                    Label("Close All Above", systemImage: "arrow.up.to.line")
                }
            }

            if let position = siblings.firstIndex(where: { $0.id == itemID }), position + 1 < siblings.count {
                Button {
                    siblings[(position + 1)...].map(\.id).forEach(tabs.remove)
                } label: {
                    Label("Close All Below", systemImage: "arrow.down.to.line")
                }
            }
        }
    }
}
