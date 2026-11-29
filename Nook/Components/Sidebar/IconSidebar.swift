// Licensed under GPL-3.0. See LICENSE.
//
//  IconSidebar.swift
//  Nook
//
//  FORK: the sidebar as icons alone: history, favorites, tabs, spaces and the Library in a narrow column, under the
//  window buttons stacked at the top. Rows are chosen, closed and menued as in the full sidebar; reordering and the
//  sidebar's cards stay with the full one.
//

import SwiftUI
import NookDesign
import NookSettings
import NookTabsCore
import NookUI
import NookWeb

struct IconSidebar: View {
    let onNewSpace: () -> Void

    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(CommandPalette.self) private var commandPalette
    @Environment(TabsController.self) private var tabs
    @Environment(\.nookSettings) private var settings

    /// Room for the three window buttons stacked at the top (14 pt each, 11 pt apart, from 16 pt down).
    private static let buttonsHeight: CGFloat = 82

    var body: some View {
        VStack(spacing: NookDesign.Spacing.rowGap) {
            IconCell(title: "Hide Sidebar", action: { browserManager.toggleSidebar(for: windowState) }) {
                NookSymbol("sidebar.left", size: NookDesign.Size.favicon)
            }
            .sidebarViewMenu(settings)
            // The toolbar has its own when the address bar is in the page.
            if !settings.topBarAddressView {
                SidebarHistoryButtons(vertical: true)
            }
            if let spaceID = windowState.spaceID {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: NookDesign.Spacing.rowGap) {
                        let favorites = tabs.favorites(of: spaceID)
                        ForEach(favorites) { cell(for: $0) }
                        if !favorites.isEmpty { Divider().padding(.horizontal, NookDesign.Spacing.md) }
                        ForEach(tabs.rows(space: spaceID), id: \.item.id) { cell(for: $0.item) }
                        IconCell(title: "New Tab", action: { commandPalette.open() }) {
                            NookSymbol("plus", size: NookDesign.Size.favicon)
                        }
                    }
                }
            } else {
                Spacer()
            }
            spaces
            IconCell(title: "Library", action: { LibraryMotion.present(windowState) }) {
                NookSymbol("tray", size: NookDesign.Size.favicon)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, settings.sidebarPosition == .left ? Self.buttonsHeight : NookDesign.Spacing.sidebarInset)
        .padding(.bottom, NookDesign.Spacing.sm)
    }

    private var spaces: some View {
        VStack(spacing: NookDesign.Spacing.xxs) {
            ForEach(tabs.switchableSpaces(for: windowState), id: \.id) { space in
                let chosen = windowState.spaceID == space.id
                IconCell(title: space.name, height: 24, action: {
                    withAnimation(NookDesign.Motion.standard) { tabs.setSpace(space.id, in: windowState) }
                }) {
                    SpaceIcon(space.icon)
                        .foregroundStyle(chosen ? space.accentColor : Color.secondary)
                        .opacity(chosen ? 1 : 0.55)
                }
            }
            if !windowState.isIncognito {
                IconCell(title: "New Space", height: 24, action: onNewSpace) {
                    NookSymbol("plus.circle", size: NookDesign.Size.favicon).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func cell(for item: Item) -> some View {
        let isFolder = item.isFolder
        IconCell(title: tabs.title(for: item), selected: !isFolder && tabs.selectedItemID(in: windowState) == item.id, action: {
            if isFolder { withAnimation(NookDesign.Motion.spring) { tabs.toggleFolder(item.id) } }
            else { tabs.select(item.id, in: windowState) }
        }) {
            if isFolder {
                NookSymbol("folder", size: NookDesign.Size.favicon)
            } else {
                ItemFavicon(item: item, session: tabs.session(for: item.id))
                    .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
            }
        }
        .contextMenu {
            if !isFolder { TabContextMenu(itemID: item.id, context: .sidebar) }
        }
    }
}

/// One square of the icon sidebar; its title shows on hover and is read out.
private struct IconCell<Icon: View>: View {
    let title: String
    var selected = false
    var height: CGFloat = 36
    let action: () -> Void
    @ViewBuilder let icon: Icon
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            icon
                .frame(width: 36, height: height)
                .nookTabSurface(selected: selected, hovered: isHovering)
        }
        .buttonStyle(.plain)
        .onHoverTracking { isHovering = $0 }
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
