// Licensed under GPL-3.0. See LICENSE.
//
//  FolderContextMenu.swift
//  Nook
//
//  Created by Bain Gurley on 2026-09-14.
//

import SwiftUI
import NookTabsCore
import NookWeb

/// Shared context menu for sidebar folders. Used both by the folder
/// header's hover menu and by its right-click menu.
public struct FolderContextMenu: View {
    let itemID: UUID
    let onRename: () -> Void

    @Environment(BrowserWindowState.self) private var windowState: BrowserWindowState?

    @Environment(TabsController.self) private var tabs

    public init(
        itemID: UUID,
        onRename: @escaping () -> Void
    ) {
        self.itemID = itemID
        self.onRename = onRename
    }

    public var body: some View {
        Group {
            Button(action: onRename) {
                Label("Rename Folder", nookIcon: "pencil")
            }
            Button {
                guard let windowState else { return }
                tabs.open(url: TabsController.homeURL, in: windowState, placement: .newTab, parent: .folder(itemID: itemID))
            } label: {
                Label("Add Tab to Folder", nookIcon: "plus")
            }
            if let item = tabs.item(itemID) {
                Button {
                    tabs.createFolderForRename(in: item.parent, after: itemID)
                } label: {
                    Label("New Folder", nookIcon: "folder.badge.plus")
                }
            }
            Button {
                tabs.createFolderForRename(in: .folder(itemID: itemID), after: nil)
            } label: {
                Label("New Folder Inside", nookIcon: "folder.badge.plus")
            }
            VegaMenuDivider()
            Button(action: alphabetize) {
                Label("Alphabetize Tabs", systemImage: "textformat.abc")
            }
            if let spaceID = windowState?.spaceID {
                Button {
                    tabs.setAllFolders(open: false, space: spaceID)
                } label: {
                    Label("Collapse All Folders", systemImage: "rectangle.compress.vertical")
                }
                Button {
                    tabs.setAllFolders(open: true, space: spaceID)
                } label: {
                    Label("Expand All Folders", systemImage: "rectangle.expand.vertical")
                }
            }
            VegaMenuDivider()
            Button(role: .destructive) {
                tabs.close(itemID)
            } label: {
                Label("Delete Folder", nookIcon: "trash")
            }
        }
    }

    /// Folders first, then tabs, each by title.
    private func alphabetize() {
        let parent = Parent.folder(itemID: itemID)
        let sorted = tabs.children(of: parent).sorted {
            if $0.isFolder != $1.isFolder { return $0.isFolder }
            return tabs.title(for: $0).localizedCaseInsensitiveCompare(tabs.title(for: $1)) == .orderedAscending
        }
        // One move, so one undo.
        tabs.move(sorted.map(\.id), to: parent, after: nil)
    }
}
