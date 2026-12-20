// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceTab.swift
//  Nook
//
//  Created by Maciek Bagiński on 30/07/2025.
//

import SwiftUI
#if os(macOS)
import AppKit
#endif
import NookDesign
import NookTabsCore
import NookWeb
import NookSettings

/// One tab row in the sidebar outline.
public struct SpaceTab: View {
    let item: Item
    var menuContext: TabMenuContext = .sidebar
    /// A tab with a trail of child tabs draws a chevron that collapses it, as a folder row does.
    var hasChildren = false
    /// The icon sidebar's form: the favicon alone, with every click, menu and preview the full row has.
    var compact = false
    /// The tabs a Shift-click runs over, where they are not the sidebar's own rows.
    var rangeIDs: [UUID]?

    @State private var isHovering: Bool = false
    @State private var isCloseHovering: Bool = false
    @State private var isResetHovering: Bool = false
    @State private var draftName: String = ""
    @State private var selectedOnPress = false
    /// Fading out before it leaves the list; the rows close up after.
    @State private var isClosing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isTextFieldFocused: Bool
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.tabActions) private var actions
    @Environment(\.nookSettings) private var nookSettings
    private let renameState = SidebarRenameState.shared

    @Environment(TabsController.self) private var tabs
    private var session: PageSession? { tabs.session(for: item.id) }
    private var isRenaming: Bool { renameState.itemID == item.id }
    /// The icon alone has no room for a name field; it opens beside it.
    private var renamesInline: Bool { isRenaming && !compact }
    private var isUnloaded: Bool { session?.isUnloaded ?? true }


    public init(
        item: Item,
        menuContext: TabMenuContext = .sidebar,
        hasChildren: Bool = false,
        compact: Bool = false,
        rangeIDs: [UUID]? = nil
    ) {
        self.item = item
        self.menuContext = menuContext
        self.hasChildren = hasChildren
        self.compact = compact
        self.rangeIDs = rangeIDs
    }

    /// The folder row's chevron; clicking it collapses the trail without selecting the tab.
    private var trailChevron: some View {
        let isOpen = tabs.isOpen(folder: item.id)
        return Button(action: {
            withAnimation(NookDesign.Motion.tabClose) { tabs.toggleFolder(item.id) }
        }) {
            NookSymbol("chevron.right", size: 15)
                .font(.system(size: NookDesign.Size.rowGlyph - 1, weight: .medium))
                .foregroundStyle(.tertiary)
                .rotationEffect(.degrees(isOpen ? 90 : 0))
                .animation(NookDesign.Motion.standard, value: isOpen)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    public var body: some View {
        let title = tabs.title(for: item)
        Button(action: {
            let current = tabs.selectedItemID(in: windowState)
            if clickHolds(.command) {
                windowState.multiSelection.toggle(item.id, current: current)
                return
            }
            if clickHolds(.shift) {
                windowState.multiSelection.extend(to: item.id, rows: rangeIDs ?? tabs.sectionTabIDs(containing: item.id, in: windowState), current: current)
                return
            }
            windowState.multiSelection.clear()
            if selectedOnPress {
                selectedOnPress = false
            } else if isCurrentTab {
                if isDoubleClick { startRename(title) }
            } else {
                if isRenaming { commitRename() }
                tabs.select(item.id, in: windowState)
            }
        }) {
            HStack(spacing: NookDesign.Tab.iconInset) {
                if hasChildren, !compact { trailChevron }
                ItemFavicon(item: item, session: session)
                    .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
                    .overlay(alignment: .bottomTrailing) {
                        // The tab DevMCP page tools act on.
                        if tabs.agentItemID == item.id {
                            Image(systemName: "sparkle")
                                .font(NookDesign.Font.micro)
                                .foregroundStyle(.primary)
                                .padding(NookDesign.Spacing.xxs / 2)
                                .background(.vegaPanel, in: Circle())
                                .offset(x: NookDesign.Spacing.xs, y: NookDesign.Spacing.xs)
                        }
                    }
                    .opacity(isUnloaded ? NookDesign.Surface.unloadedOpacity : 1)
                if !compact, let session, session.hasAudioContent || session.hasPlayingAudio || session.isAudioMuted {
                    Button(action: { session.toggleMute() }) {
                        AnimatedIcon("volume", fallback: session.isAudioMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                     size: 16, ink: .secondary,
                                     // The icon shows the state, as the media bar and Safari do: a muted tab shows the
                                     // slashed speaker, a tab that is making sound shows the speaker with waves.
                                     toggled: session.isAudioMuted)
                    }
                    .buttonStyle(.plain)
                    .vegaHelp(session.isAudioMuted ? "Unmute" : "Mute")
                }

                if compact {
                    EmptyView()
                } else if isRenaming {
                    nameField(title)
                } else {
                    // Hidden shrinkable copy sizes the row; the visible copy is laid out at
                    // full width and faded, so long titles never widen the row.
                    Text(title)
                        .font(NookDesign.Tab.font)
                        .lineLimit(1)
                        .hidden()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .leading) {
                            label(title)
                                .font(NookDesign.Tab.font)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                // Ends in "…" at the row's width (before the close button on hover).
                                .padding(.trailing, isHovering ? NookDesign.Size.row + (showsReset ? NookDesign.Size.rowButton : 0) : 0)
                                .id(title)
                                .transition(.blurReplace)
                        }
                        // Only a rename animates; a page changing its own title swaps without motion.
                        .animation(NookDesign.Motion.spring, value: item.customTitle)
                        .textSelection(.disabled)
                        .opacity(isUnloaded ? NookDesign.Surface.unloadedOpacity : 1)
                }
                // Chromium draws this tab, not WebKit; the close button takes its place on hover.
                if !compact, !isHovering, session?.chromium != nil {
                    Text("Chromium")
                        .font(NookDesign.Font.micro.weight(.bold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, NookDesign.Spacing.xs)
                        .padding(.vertical, 1)
                        .background(NookDesign.Surface.fillPressed, in: NookDesign.Radius.shape(NookDesign.Radius.xs))
                        .accessibilityLabel("Shown by Chromium")
                }
            }
            .overlay(alignment: .trailing) {
                if isHovering, !compact {
                    HStack(spacing: 0) {
                        // Resets a pinned tab whose page left its pinned URL; sits left of close and fades in with it.
                        if showsReset {
                            Button { tabs.resetToHome(item.id) } label: {
                                NookSymbol("arrow.uturn.backward", size: 15)
                                    .font(NookDesign.Font.secondary)
                                    .foregroundStyle(.primary)
                                    .frame(width: NookDesign.Size.rowButton, height: NookDesign.Size.rowButton)
                                    .background(isResetHovering ? NookDesign.Surface.fillPressed : Color.clear)
                                    .clipShape(NookDesign.Radius.shape(NookDesign.Radius.sm))
                            }
                            .buttonStyle(.plain)
                            .vegaHelp("Reset to Pinned URL")
                            .onHoverTracking { isResetHovering = $0 }
                        }
                        // Synced loaded tabs: "-" unloads the page; unloaded synced tabs: "x" removes the item;
                        // tabs section: "x" closes.
                        let useUnload = tabs.isSynced(item.id) && !isUnloaded
                        Button(action: { dismiss(unloading: useUnload) }) {
                            Group {
                                if useUnload { NookSymbol("minus", size: 15).font(NookDesign.Font.secondary) }
                                else { AnimatedIcon("error", fallback: "xmark", size: 14) }
                            }
                                .foregroundColor(.primary)
                                .frame(width: NookDesign.Size.rowButton, height: NookDesign.Size.rowButton)
                                .background(isCloseHovering ? NookDesign.Surface.fillPressed : Color.clear)
                                .clipShape(NookDesign.Radius.shape(NookDesign.Radius.sm))
                        }
                        .buttonStyle(PlainButtonStyle())
                        .vegaHelp(useUnload ? "Unload" : "Close")
                        .onHoverTracking { hovering in
                            isCloseHovering = hovering
                        }
                    }
                }
            }
            .padding(.leading, compact ? 0 : NookDesign.Tab.iconInset)
            .padding(.trailing, compact ? 0 : isHovering ? NookDesign.Tab.buttonInset : NookDesign.Tab.textInset)
            .frame(height: NookDesign.Tab.height)
            .frame(width: compact ? NookDesign.Size.chromeControl : nil)
            .frame(minWidth: 0, maxWidth: compact ? nil : .infinity)
            .contentShape(Rectangle())
            .overlay {
                if renamesInline {
                    NookDesign.Radius.shape(NookDesign.Tab.radius)
                        .strokeBorder(accentColor, lineWidth: NookDesign.Size.hairlineWidth)
                }
            }
            .nookTabSurface(selected: isCurrentTab || isMultiSelected, hovered: isHovering)
            // The icon has no room beside it, so close and sound sit on its corners, over the surface that would clip them.
            .overlay(alignment: .topTrailing) {
                if compact, isHovering {
                    let useUnload = tabs.isSynced(item.id) && !isUnloaded
                    badge(useUnload ? "Unload" : "Close", action: { dismiss(unloading: useUnload) }) {
                        if useUnload { NookSymbol("minus", size: 11) } else { AnimatedIcon("error", fallback: "xmark", size: 11) }
                    }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if compact, let session, session.hasAudioContent || session.hasPlayingAudio || session.isAudioMuted {
                    badge(session.isAudioMuted ? "Unmute" : "Mute", action: { session.toggleMute() }) {
                        AnimatedIcon("volume", fallback: session.isAudioMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                     size: 12, ink: .primary, toggled: session.isAudioMuted)
                    }
                }
            }
            // The full row's chevron, for a tab with child tabs.
            .overlay(alignment: .bottomLeading) {
                if compact, hasChildren {
                    let isOpen = tabs.isOpen(folder: item.id)
                    badge(isOpen ? "Hide Child Tabs" : "Show Child Tabs",
                          action: { withAnimation(NookDesign.Motion.tabClose) { tabs.toggleFolder(item.id) } }) {
                        NookSymbol("chevron.right", size: 11).rotationEffect(.degrees(isOpen ? 90 : 0))
                    }
                }
            }
            // Developer Mode on this tab's site, marked as Arc marks it.
            .overlay {
                if nookSettings.isDeveloperSite(tabs.currentURL(for: item)?.host) {
                    NookDesign.Radius.shape(NookDesign.Tab.radius)
                        .strokeBorder(Color.yellow, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
            }
        }
        .buttonStyle(NookTabButtonStyle(onPress: selectOnPress))
        // Hovering raises a preview card beside the row (drawn by the window), not a tooltip repeating the name.
        .anchorPreference(key: TabHoverAnchorKey.self, value: .bounds) { isHovering && !isRenaming ? [item.id: $0] : [:] }
        .accessibilityLabel(title)
        .vegaPopover(isPresented: Binding(get: { compact && isRenaming }, set: { if !$0 { commitRename() } }), arrowEdge: .trailing) {
            nameField(title)
                .frame(width: 220)
                .padding(NookDesign.Spacing.md)
                .spacePopover()
        }
        .padding(.vertical, NookDesign.Tab.verticalInset)
        .onHoverTracking { hovering in
            withAnimation(NookDesign.Motion.hover(hovering)) {
                isHovering = hovering
            }
            // Read by the middle-click handler in AppDelegate. Only clear the slot if
            // it still points at this row, so the enter of the next row wins the race
            // against the exit of this one.
            if hovering {
                windowState.hoveredItemID = item.id
            } else if windowState.hoveredItemID == item.id {
                windowState.hoveredItemID = nil
            }
        }
        .opacity(isClosing ? 0 : 1)
        .allowsHitTesting(!isClosing)
        .onChange(of: isTextFieldFocused) { _, focused in
            if isRenaming && !focused { commitRename() }
        }
        .onChange(of: isRenaming) { _, renaming in
            if renaming { draftName = title }
        }
        .vegaContextMenu {
            TabContextMenu(itemID: item.id, context: menuContext)
                .environment(windowState)
                .environment(tabs)
                .environment(\.tabActions, actions)
        }
    }

    private var accentColor: Color { actions?.accentColor ?? .accentColor }

    private func dismiss(unloading: Bool) {
        // FORK: a tab's own children stay as tabs when it closes; remove only an unloaded synced item.
        if unloading { return tabs.unload(item.id) }
        guard !isClosing else { return }
        let remove = { [tabs, item] in
            if tabs.isSynced(item.id) { tabs.remove(item.id) } else { tabs.close(item.id) }
            // The next row slides under the pointer; let it show its close button.
            HoverResync.request(after: NookDesign.Motion.tabCloseDuration)
        }
        // The row fades where it is, then the rows below close the gap (Reduce Motion: at once).
        guard !reduceMotion else { return remove() }
        withAnimation(NookDesign.Motion.tabClose) { isClosing = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + NookDesign.Motion.tabCloseDuration, execute: remove)
    }

    private func badge<Icon: View>(_ title: String, action: @escaping () -> Void, @ViewBuilder icon: () -> Icon) -> some View {
        Button(action: action) {
            icon()
                .foregroundStyle(.primary)
                .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                .background(.vegaPanel, in: NookDesign.Radius.shape(NookDesign.Radius.sm))
                .overlay(NookDesign.Radius.shape(NookDesign.Radius.sm).strokeBorder(NookDesign.Surface.hairline))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .vegaHelp(title)
        .accessibilityLabel(title)
    }

    private func nameField(_ title: String) -> some View {
        TextField("", text: $draftName)
            .font(NookDesign.Tab.font)
            .foregroundStyle(.primary)
            .opacity(isUnloaded ? NookDesign.Surface.unloadedOpacity : 1)
            .textFieldStyle(.plain)
            .onSubmit { commitRename() }
            .onEscapeKey { renameState.itemID = nil }
            .focused($isTextFieldFocused)
            .onAppear {
                if draftName.isEmpty { draftName = title }
                isTextFieldFocused = true
            }
    }

    /// The row text: tidied (`TidyTitles`), and a search page's site in a softer tone after its query.
    private func label(_ title: String) -> Text {
        let tidy = tabs.tidyTitle(for: item)
        guard tidy.showsSite, let site = tidy.siteName else { return Text(tidy.title) }
        return Text(tidy.title) + Text("  " + site).foregroundColor(.secondary)
    }

    private var isMultiSelected: Bool {
        windowState.multiSelection.contains(item.id) && tabs.selectedItems(in: windowState).contains(item.id)
    }

    /// Whether the key is down for the click being handled.
    private func clickHolds(_ key: EventModifiers) -> Bool {
        #if os(macOS)
        let flags = NSEvent.modifierFlags
        return key == .command ? flags.contains(.command) : flags.contains(.shift)
        #else
        return false
        #endif
    }

    /// The first click of a double click selects the tab, the second renames it.
    private var isDoubleClick: Bool {
        #if os(macOS)
        return NSApp.currentEvent?.clickCount == 2
        #else
        return false
        #endif
    }

    private var isCurrentTab: Bool {
        tabs.selectedItemID(in: windowState) == item.id
    }

    private var showsReset: Bool { tabs.hasLeftHome(item.id) }

    /// A plain press on another tab selects it at once; the release then has nothing to do.
    private func selectOnPress() {
        selectedOnPress = false
        guard !isCurrentTab, !clickHolds(.command), !clickHolds(.shift) else { return }
        windowState.multiSelection.clear()
        selectedOnPress = true
        tabs.select(item.id, in: windowState)
    }

    private func startRename(_ title: String) {
        draftName = title
        renameState.itemID = item.id
        isTextFieldFocused = true
    }

    /// Empty input clears the custom title.
    private func commitRename() {
        guard isRenaming else { return }
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        renameState.itemID = nil
        isTextFieldFocused = false
        if name != tabs.title(for: item) || name.isEmpty {
            tabs.rename(item.id, name.isEmpty ? nil : name)
        }
    }
}
