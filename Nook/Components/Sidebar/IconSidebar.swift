// Licensed under GPL-3.0. See LICENSE.
//
//  IconSidebar.swift
//  Nook
//
//  FORK: the sidebar as icons alone, under the window buttons stacked at the top. The list is the full sidebar's own,
//  folders opening in place; favorites are one cell that opens beside it, only the current space shows, and names
//  appear on hover. Each of the full sidebar's cards has a cell, shown when the card would be, that opens it.
//

import SwiftUI
import NookDesign
import NookSettings
import NookTabsCore
import NookUI
import NookWeb

struct IconSidebar: View {
    @Environment(\.self) private var environment
    let onNewSpace: () -> Void
    /// The menu on the list's empty part.
    let listMenu: () -> AnyView

    @EnvironmentObject private var browserManager: BrowserManager
    @EnvironmentObject private var hoverManager: HoverSidebarManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(CommandPalette.self) private var commandPalette
    @Environment(WindowRegistry.self) private var windowRegistry
    @Environment(TabsController.self) private var tabs
    @Environment(\.nookSettings) private var settings
    @Environment(\.nookSidebarPalette) private var palette
    @Environment(\.windowButtonsAway) private var buttonsAway
    @Environment(\.menuBarCover) private var menuBarCover

    /// Room for the three window buttons stacked at the top (14 pt each, 11 pt apart, from 16 pt down).
    private static let buttonsHeight: CGFloat = 82
    static let flyoutWidth: CGFloat = 247   // the full sidebar's default width, for its rows
    private static let flyoutHeight: CGFloat = 420
    private static let favoriteWidth: CGFloat = 48

    /// The list open beside its cell, one at a time.
    private enum Flyout: Equatable { case favorites, spaces, video, media, sharing, password, news, notes, cast, downloads }
    @State private var flyout: Flyout?
    @State private var passwords = PasswordPrompter.shared
    @State private var notes = NoteStore.shared
    /// The last background page heard playing, so its controls stay after a pause.
    @State private var mediaID: UUID?
    @State private var swipe = SwipeWatch()
    @ObservedObject private var drag = NookDragSessionManager.shared

    var body: some View {
        VStack(spacing: NookDesign.Spacing.rowGap) {
            IconCell(title: "Hide Sidebar", keys: browserManager.shortcutText(ShortcutAction.toggleSidebar.rawValue),
                     height: NookDesign.Size.iconButton, action: { browserManager.toggleSidebar(for: windowState) }) {
                NookSymbol("sidebar.left", size: NookDesign.Size.favicon)
            }
            .sidebarViewMenu(settings)
            // The toolbar has its own when the address bar is in the page.
            if !windowState.showsAddressBarAbove(settings) {
                SidebarHistoryButtons(vertical: true)
            }
            if let spaceID = windowState.spaceID {
                rule
                favorites(of: spaceID)
                list(of: spaceID)
            } else {
                Spacer()
            }
            cards
            // Only while something is blocked: the address field that shows it is not in this view.
            if tabs.selectedSession(in: windowState)?.blockedPopup != nil, !windowState.showsAddressBarAbove(settings) {
                BlockedPopupButton(anchorsPanel: true)
            }
            agentSpace
            currentSpace
            library
        }
        // The Library covers the sidebar, so nothing stays open beside it.
        .onChange(of: windowState.isSidebarMenuVisible) { _, open in if open { flyout = nil } }
        // A sideways swipe changes space, as the full sidebar's pages do.
        .onHoverTracking { swipe.isOver = $0 }
        .onAppear { swipe.start { step in turnSpace(step) } }
        .onChange(of: playingElsewhere, initial: true) { _, id in if let id { mediaID = id } }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { if let video = windowState.sidebarPiPController { SidebarPiPRailDrop(controller: video) } }
        // With the buttons away the first cell starts level with the page beside it.
        .padding(.top, buttonsAway ? NookDesign.Spacing.md : Self.buttonsHeight + menuBarCover)
        .padding(.bottom, NookDesign.Spacing.sm)
        // The floating sidebar stays while one of its lists is open.
        .onChange(of: flyout) { _, now in hoverManager.setSiteSettingsOpen(now != nil, in: windowState.id) }
        .onDisappear {
            swipe.stop()
            hoverManager.setSiteSettingsOpen(false, in: windowState.id)
        }
    }

    @ViewBuilder
    private var rule: some View {
        Group {
            // A system divider takes the light text tint and comes out dark.
            if let palette { Rectangle().fill(palette.line).frame(height: NookDesign.Size.hairlineWidth) } else { Divider() }
        }
        .padding(.horizontal, NookDesign.Spacing.lg).padding(.vertical, NookDesign.Spacing.xxs)
    }

    // MARK: - Favorites

    @ViewBuilder
    private func favorites(of spaceID: UUID) -> some View {
        let items = tabs.favorites(of: spaceID)
        // There even when empty, to drop the first one on; a private window and a locked space have none, as in the
        // full sidebar.
        if !windowState.isIncognito, !SpaceLock.shared.isLocked(spaceID) {
            // The favorite on the page marks the cell as chosen; the cell keeps its own icon.
            let shown = items.first { $0.id == tabs.selectedItemID(in: windowState) }
            dropCell("Favorites", zone: .favorites(spaceID: spaceID), drop: { id in
                dropGroup(id) { tabs.dropOnFavorites(id, spaceID: spaceID, index: items.count) }
            }) {
                // The pointer opens the list and its pop-up follows it; the click is for the keyboard and VoiceOver.
                IconCell(title: "Favorites", selected: shown != nil, labelled: false, action: { flyout = .favorites }) {
                    FourSparkles().frame(width: FourSparkles.side, height: FourSparkles.side)
                }
            }
            .onHoverTracking { if $0, flyout == nil { flyout = .favorites } }
            .vegaContextMenu { AddToFavoritesItem(spaceID: spaceID).environment(windowState).environment(tabs) }
            .sidebarPopup(isPresented: presenting(.favorites), tint: panel, staysOpen: true) {
                // As wide as its tiles, so the space around them is the same on both sides.
                let columns = items.isEmpty ? 4 : min(4, max(items.count, 2))
                let width = CGFloat(columns) * Self.favoriteWidth + CGFloat(columns - 1) * NookDesign.Spacing.favoriteGap
                flyoutList(width: width + NookDesign.Spacing.md * 2) {
                    // Dragged and dropped as the full sidebar's tiles are: reorder here, or out into the list.
                    NookDropZoneHostView(zoneID: .favorites(spaceID: spaceID),
                                         layout: .grid(count: items.count, columns: columns), manager: drag,
                                         onDrop: { id, at in dropGroup(id) { tabs.dropOnFavorites(id, spaceID: spaceID, index: at.index) } }) {
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.favoriteWidth), spacing: NookDesign.Spacing.favoriteGap), count: columns),
                                  spacing: NookDesign.Spacing.favoriteGap) {
                            ForEach(items) { item in
                                NookDragSourceView(item: NookDragItem(tabId: item.id, title: tabs.title(for: item),
                                                                      urlString: tabs.currentURL(for: item)?.absoluteString ?? ""),
                                                   icon: tabs.session(for: item.id)?.favicon,
                                                   zoneID: .favorites(spaceID: spaceID), manager: drag) {
                                    FavoriteTile(palette: palette, selected: shown?.id == item.id, badge: tabs.unreadCount(for: item), action: {
                                        flyout = nil
                                        browserManager.openFavorite(item.id, in: windowState)
                                    }) { favicon(item) }
                                    .vegaHelp(tabs.title(for: item))
                                    .accessibilityLabel(tabs.title(for: item))
                                    .vegaContextMenu { TabContextMenu(itemID: item.id, context: .favorite) }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: NookDesign.Size.favoriteTile)
                        .overlay {
                            if items.isEmpty {
                                Text("Drag to add Favorites").font(NookDesign.Font.secondary).foregroundStyle(.secondary)
                            }
                        }
                        .environment(windowState)
                        .environment(tabs)
                    }
                }
            }
        }
    }

    // MARK: - Pinned, folders and tabs

    /// The full sidebar's own list, so order, selecting, dragging and its menus are the same.
    private func list(of spaceID: UUID) -> some View {
        SpaceView(spaceID: spaceID, isActive: true, isSidebarHovered: .constant(false), isCompact: true, onNewSpace: onNewSpace)
            .vegaContextMenu { listMenu() }
            // Soft ends, so a cut-off icon reads as more to scroll.
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: NookDesign.Spacing.md)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: NookDesign.Spacing.xl)
                }
            }
    }

    // MARK: - Dropping

    /// A cell a dragged tab can be dropped on. Its name is read outside the drop host, which keeps preferences in.
    private func dropCell<Cell: View>(_ title: String, zone: DropZoneID, drop: @escaping (UUID) -> Void,
                                      @ViewBuilder cell: () -> Cell) -> some View {
        let content = cell()
        return NookDropZoneHostView(zoneID: zone, manager: drag, onDrop: drop) {
            content
                .environmentObject(browserManager)
                .environmentObject(hoverManager)
                .environment(windowState)
                .environment(tabs)
                .environment(\.nookSettings, settings)
        }
        .fixedSize()
        .iconSidebarLabel(flyout == nil ? title : nil)
    }

    /// Takes the other selected tabs along, as a drop in the full sidebar does.
    private func dropGroup(_ id: UUID, land: @escaping () -> Void) {
        let group = tabs.selectedItems(in: windowState)
        guard group.contains(id) else { return land() }
        tabs.dropGroup(group, dragged: id, drop: land)
        windowState.multiSelection.clear()
    }

    // MARK: - Cards

    private var pendingPassword: Bool {
        passwords.pending.map { $0.itemID == windowState.selectedItemID } == true
    }

    private var playingElsewhere: UUID? {
        // The controls show for the media sites alone, as in the full sidebar.
        tabs.sessions.first {
            ($0.hasPlayingAudio || $0.hasPlayingVideo) && $0.itemID != windowState.selectedItemID && MediaControlsManager.isMediaHostURL($0.url)
                && !tabs.isLocked(item: $0.itemID)
        }?.itemID
    }

    /// One cell for each card the full sidebar would be showing.
    @ViewBuilder
    private var cards: some View {
        let playing = mediaID.flatMap { tabs.session(for: $0) }
        let video = windowState.sidebarPiPController
        if let video, video.isDocked {
            card(.video, title: "Video", symbol: "video") { SidebarPiPCard(controller: video) }
        } else if let video, video.isFloating, video.isDragging {
            SidebarPiPSlot(controller: video)
        }
        // The docked video's own cell holds its controls.
        if let playing, playing.itemID != windowState.selectedItemID, !(video?.isDocked == true && video?.itemID == playing.itemID),
           playing.hasPlayingAudio || playing.hasPlayingVideo || playing.hasAudioContent {
            card(.media, title: "Media", symbol: "speaker.wave.2.fill") { MediaControlsView() }
        }
        if SharingBar.isShown(in: windowState) {
            card(.sharing, title: "Sharing", symbol: "display", marked: true) { SharingBar() }
        }
        if pendingPassword {
            card(.password, title: "Save Password", symbol: "key", opens: true) { SavePasswordBar() }
        }
        if windowState.isCastBarVisible {
            card(.cast, title: "Cast", symbol: "airplayvideo", opens: true) { CastBar() }
        }
        // The update card takes the "what's new" one's place, as in the full sidebar.
        let update = browserManager.updateAvailability != nil || settings.debugToggleUpdateNotification
        let news = browserManager.whatsNewVersion != nil && browserManager.updateAvailability == nil
        if update || news {
            card(.news, title: update ? "Update Available" : "What's New", symbol: "arrow.down.circle", marked: true) {
                VStack(spacing: NookDesign.Spacing.md) {
                    if update {
                        SidebarUpdateNotification(downloadsMenuVisible: false).padding(.horizontal, NookDesign.Spacing.sidebarInset)
                        if news { rule }
                    }
                    if news { SidebarWhatsNewCard().padding(.horizontal, NookDesign.Spacing.sidebarInset) }
                }
            }
        }
        if !notes.notes(in: windowState.spaceID).isEmpty {
            card(.notes, title: "Notes", symbol: "note.text") { NotesSection() }
        }
    }

    /// `opens`: a card the full sidebar puts up unasked, so its list opens by itself once the cell is there.
    private func card<Content: View>(_ which: Flyout, title: String, symbol: String, marked: Bool = false, opens: Bool = false,
                                     @ViewBuilder content: @escaping () -> Content) -> some View {
        IconCell(title: title, height: NookDesign.Size.iconButton, labelled: flyout == nil,
                 action: { flyout = flyout == which ? nil : which }) {
            NookSymbol(symbol, size: NookDesign.Size.favicon)
                .overlay(alignment: .topTrailing) {
                    if marked { Circle().fill(NookDesign.Surface.accent).frame(width: NookDesign.Spacing.sm, height: NookDesign.Spacing.sm) }
                }
        }
        .task {
            guard opens else { return }
            // A menu that asked for it is still closing, and would take the list with it.
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { flyout = which }
        }
        .onDisappear { if flyout == which { flyout = nil } }
        .beside(tint: panel, isPresented: presenting(which), onRight: onRight) {
            content()
                .padding(.vertical, NookDesign.Spacing.md)
                .frame(width: Self.flyoutWidth)
                .environmentObject(browserManager)
                .environment(windowState)
                .environment(windowRegistry)
                .environment(tabs)
                .environment(\.nookSettings, settings)
                // The popover's translucent panel is the card's surface; its white text needs it dark.
                .environment(\.nookBareCard, true)
        }
    }

    @ViewBuilder
    private var agentSpace: some View {
        if !windowState.isIncognito, let agent = tabs.agentSpaceID, windowState.spaceID != agent,
           !tabs.displayOrder(inSpace: agent).isEmpty {
            let count = tabs.displayOrder(inSpace: agent).count
            IconCell(title: "Agent · \(count) \(count == 1 ? "tab" : "tabs")", height: NookDesign.Size.iconButton, action: {
                withAnimation(NookDesign.Motion.standard) { tabs.setSpace(agent, in: windowState) }
            }) {
                Image(systemName: "sparkles")
                    .foregroundStyle(NookDesign.Surface.agentGradient)
                    .nookPulse(while: tabs.agentCallsInFlight > 0)
            }
        }
    }

    /// The Library, its pages on a right click, its download ring, and recent downloads and media on hover.
    private var library: some View {
        let downloading = !browserManager.downloadManager.activeDownloads.isEmpty
        let hasDownloads = !browserManager.downloadManager.recentDownloads.isEmpty
        return IconCell(title: "Library", height: NookDesign.Size.iconButton, labelled: flyout == nil && !hasDownloads,
                        action: { flyout = nil; LibraryMotion.present(windowState) }) {
            ZStack {
                NookSymbol("tray", size: NookDesign.Size.favicon).opacity(downloading ? 0 : 1)
                DownloadIndicator().allowsHitTesting(false)
            }
        }
        .anchorPreference(key: DownloadsButtonAnchorKey.self, value: .bounds) { $0 }
        .onHoverTracking {
            guard $0 else { return }
            CaptureLibrary.shared.prepareRecent()
            // Not over the Library itself: a click opens it with the pointer still on the cell.
            if flyout == nil, hasDownloads, !windowState.isSidebarMenuVisible { flyout = .downloads }
        }
        .sidebarPopup(isPresented: Binding(get: { flyout == .downloads }, set: { if !$0, flyout == .downloads { flyout = nil } }),
                      tint: panel, staysOpen: true) {
            SidebarMenuHoverDownloads(isVisible: true)
                .padding(.vertical, NookDesign.Spacing.md)
                .frame(width: Self.flyoutWidth)
                .environmentObject(browserManager)
        }
        .vegaContextMenu { LibraryMenu().environmentObject(browserManager).environment(windowState) }
    }

    /// The next space (or the one before); pulling back past the first opens the Library.
    private func turnSpace(_ step: Int) {
        let spaces = tabs.switchableSpaces(for: windowState)
        guard !windowState.isSidebarMenuVisible, let at = spaces.firstIndex(where: { $0.id == windowState.spaceID }) else { return }
        if spaces.indices.contains(at + step) {
            withAnimation(NookDesign.Motion.standard) { tabs.setSpace(spaces[at + step].id, in: windowState) }
        } else if step < 0, !windowState.isIncognito {
            windowState.sidebarMenuSelectedTab = .spaces
            LibraryMotion.present(windowState)
        }
    }

    // MARK: - Spaces

    @ViewBuilder
    private var currentSpace: some View {
        if let space = windowState.spaceID.flatMap({ id in tabs.switchableSpaces(for: windowState).first { $0.id == id } }) {
            IconCell(title: space.name, height: NookDesign.Size.iconButton, labelled: flyout == nil,
                     action: { flyout = flyout == .spaces ? nil : .spaces }) {
                // On the sidebar's own colour; the flyout's dark panel below keeps each space's.
                SpaceIcon(space.icon).foregroundStyle(palette?.mark ?? space.accentColor)
            }
            .spaceMenu(space)
            .beside(tint: panel, isPresented: presenting(.spaces), onRight: onRight) {
                flyoutList {
                    if !windowState.isIncognito, tabs.profiles.count > 1 {
                        ProfileRows(done: { flyout = nil })
                            .environmentObject(browserManager)
                            .environment(windowState)
                            .environment(tabs)
                        VegaMenuDivider()
                    }
                    FlyoutTitle("Spaces")
                    ForEach(tabs.switchableSpaces(for: windowState), id: \.id) { other in
                        FlyoutButton(selected: other.id == space.id, action: {
                            flyout = nil
                            withAnimation(NookDesign.Motion.standard) { tabs.setSpace(other.id, in: windowState) }
                        }) {
                            FlyoutRow(other.name) { SpaceIcon(other.icon).foregroundStyle(other.accentColor) }
                        }
                        .spaceMenu(other)
                        .environment(windowState)
                        .environment(tabs)
                    }
                    if !windowState.isIncognito {
                        FlyoutButton(action: { flyout = nil; onNewSpace() }) {
                            FlyoutRow("New Space") { NookSymbol("plus.circle", size: NookDesign.Size.favicon) }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Parts

    private var onRight: Bool { settings.sidebarPosition == .right }

    /// What an opened view sits on: the space's colour, deep enough that nothing behind it shows through.
    private var panel: Color { environment.vegaPanelColour }

    private func presenting(_ which: Flyout) -> Binding<Bool> {
        Binding(get: { flyout == which }, set: { if !$0, flyout == which { flyout = nil } })
    }

    private func favicon(_ item: Item) -> some View {
        FavoriteIcon(item: item, session: tabs.session(for: item.id))
            .frame(height: NookDesign.Size.favicon)
            .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
    }

    /// A list that scrolls only when it is taller than its limit.
    private func flyoutList<Rows: View>(width: CGFloat = IconSidebar.flyoutWidth, @ViewBuilder rows: () -> Rows) -> some View {
        let content = VStack(alignment: .leading, spacing: NookDesign.Spacing.rowGap) {
            rows()
        }
        .padding(NookDesign.Spacing.md)
        return ViewThatFits(in: .vertical) {
            content
            ScrollView { content }.scrollIndicators(.never)
        }
        .frame(width: width)
        .frame(maxHeight: Self.flyoutHeight)
    }
}

private extension View {
    /// A list that opens beside an icon sidebar cell, toward the page.
    func beside<Content: View>(tint: Color, isPresented: Binding<Bool>, onRight: Bool,
                               @ViewBuilder content: @escaping () -> Content) -> some View {
        sidebarPopup(isPresented: isPresented, tint: tint, content: content)
    }
}

/// Watches for a sideways trackpad swipe while the pointer is on the sidebar: one step per gesture.
@MainActor
private final class SwipeWatch {
    var isOver = false
    private var monitor: Any?
    private var travel: CGFloat = 0
    private var spent = false
    private static let distance: CGFloat = 40

    func start(_ turn: @escaping (Int) -> Void) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, self.isOver, event.hasPreciseScrollingDeltas, event.momentumPhase == [] else { return event }
            if event.phase == .began { self.travel = 0; self.spent = false }
            guard abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else { return event }
            self.travel += event.scrollingDeltaX
            if !self.spent, abs(self.travel) > Self.distance {
                self.spent = true
                turn(self.travel < 0 ? 1 : -1)
            }
            return event
        }
    }

    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
    }
}

/// A favorite in the pop-up, in the full sidebar's colours. It acts on the release: the pop-up closes then, and a press may
/// be the start of a drag.
private struct FavoriteTile<Icon: View>: View {
    /// The sidebar's; a pop-up is given none.
    let palette: SidebarPalette?
    let selected: Bool
    var badge: Int?
    let action: () -> Void
    @ViewBuilder let icon: Icon
    @State private var isHovering = false

    private var fill: Color {
        if let palette { return selected ? palette.chosenTile : isHovering ? palette.tileHover : palette.tile }
        return selected ? NookDesign.Surface.selection : isHovering ? NookDesign.Surface.fillPressed : NookDesign.Surface.fill
    }

    var body: some View {
        let shape = NookDesign.Radius.shape(NookDesign.Tab.radius)
        Button(action: action) {
            icon
                .frame(maxWidth: .infinity)
                .frame(height: NookDesign.Size.favoriteTile)
                .background(shape.fill(fill))
                .overlay { if selected, let palette { shape.strokeBorder(palette.ink.opacity(0.35), lineWidth: 1) } }
                .contentShape(shape)
                .animation(NookDesign.Motion.hover(isHovering), value: isHovering)
                .unreadBadge(badge)
                .environment(\.nookSidebarPalette, palette)
        }
        .buttonStyle(.plain)
        .onHoverTracking { isHovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A row in one of those lists.
private struct FlyoutButton<Label: View>: View {
    var selected = false
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            label
                .contentShape(Rectangle())
                .nookTabSurface(selected: selected, hovered: isHovering)
        }
        .buttonStyle(.plain)
        .onHoverTracking { isHovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// What such a row holds.
private struct FlyoutRow<Icon: View>: View {
    let title: String
    let end: String?
    let icon: Icon

    init(_ title: String, end: String? = nil, @ViewBuilder icon: () -> Icon) {
        self.title = title
        self.end = end
        self.icon = icon()
    }

    var body: some View {
        HStack(spacing: NookDesign.Tab.iconInset) {
            icon.frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
            Text(title).font(NookDesign.Font.body).lineLimit(1)
            Spacer(minLength: 0)
            if let end { Text(end).font(NookDesign.Font.caption).foregroundStyle(.secondary).fixedSize() }
        }
        .padding(.leading, NookDesign.Tab.iconInset)
        .padding(.trailing, NookDesign.Tab.textInset)
        .frame(height: NookDesign.Tab.height)
    }
}

private struct FlyoutTitle: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title).font(NookDesign.Font.captionStrong).foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, NookDesign.Tab.iconInset)
            .padding(.bottom, NookDesign.Spacing.xs)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The profiles, the window's own chosen. Another opens in its own window, so sign-ins never mix in one.
private struct ProfileRows: View {
    let done: () -> Void
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(TabsController.self) private var tabs

    var body: some View {
        let own = tabs.profileID(of: windowState)
        FlyoutTitle("Profile")
        ForEach(tabs.profiles) { profile in
            FlyoutButton(selected: profile.id == own, action: {
                done()
                if profile.id != own { browserManager.openWindow(forProfile: profile.id) }
            }) {
                FlyoutRow(profile.name, end: profile.id == own ? nil : "Opens window") {
                    ProfileAvatarView(id: profile.id, size: NookDesign.Size.favicon)
                }
            }
        }
        FlyoutButton(action: { done(); browserManager.openSettings(tab: .spaces) }) {
            FlyoutRow("Manage Profiles…") { NookSymbol("gearshape", size: NookDesign.Size.favicon) }
        }
    }
}

/// The full sidebar's profile picture, in its title row. Not there with one profile or in a private window.
struct ProfileButton: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(TabsController.self) private var tabs
    @State private var open = false

    var body: some View {
        if !windowState.isIncognito, tabs.profiles.count > 1, let own = tabs.profileID(of: windowState) {
            let name = tabs.profiles.first { $0.id == own }?.name ?? ""
            Button { open.toggle() } label: { ProfileAvatarView(id: own, size: 20) }
                .nookSidebarIconButtons(size: 24)
                .accessibilityLabel("Profile: \(name)")
                .vegaHelp("Profile: \(name)")
                .vegaPopover(isPresented: $open) {
                    VStack(alignment: .leading, spacing: NookDesign.Spacing.rowGap) { ProfileRows(done: { open = false }) }
                        .padding(NookDesign.Spacing.md)
                        .frame(width: IconSidebar.flyoutWidth)
                        .environmentObject(browserManager)
                        .environment(windowState)
                        .environment(tabs)
                }
        }
    }
}

/// One cell of the icon sidebar; its title shows beside it on hover and is read out.
struct IconCell<Icon: View>: View {
    let title: String
    /// The keys that do the same, shown beside the name on hover.
    var keys: String? = nil
    var selected = false
    var height: CGFloat = 36
    /// Off while a list is open, which the name would cover.
    var labelled = true
    /// No fill under the pointer or when chosen: for a cell already on a folder's ground.
    var plain = false
    let action: () -> Void
    @ViewBuilder let icon: Icon
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            icon
                .frame(width: 36, height: height)
                .nookTabSurface(selected: selected && !plain, hovered: isHovering && !plain)
        }
        .buttonStyle(.plain)
        .onHoverTracking { isHovering = $0 }
        .iconSidebarLabel(labelled ? keys.map { "\(title)  \($0)" } ?? title : nil)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Cards beside their cells

extension EnvironmentValues {
    /// True where a sidebar card sits in a panel of its own, so it draws no surface.
    @Entry var nookBareCard = false
}

extension View {
    /// The translucent card the full sidebar's notices sit on.
    @ViewBuilder
    func sidebarCardSurface(bare: Bool) -> some View {
        if bare { self } else { nookGlassSurface(in: NookDesign.Radius.shape(NookDesign.Tab.folderRadius)) }
    }

    /// The same for the cards in the sidebar itself (media, cast, passwords): a box raised off its ground.
    @ViewBuilder
    func sidebarBoxSurface<S: InsettableShape>(in shape: S, bare: Bool) -> some View {
        if bare { self } else { background(shape.fill(NookDesign.Surface.lift)).environment(\.vegaOnBox, true) }
    }
}

// MARK: - Names on hover

/// The name of the icon sidebar cell under the pointer, and where that cell is.
struct IconSidebarLabel {
    let title: String
    let anchor: Anchor<CGRect>
}

struct IconSidebarLabelKey: PreferenceKey {
    static var defaultValue: IconSidebarLabel?
    static func reduce(value: inout IconSidebarLabel?, nextValue: () -> IconSidebarLabel?) {
        value = nextValue() ?? value
    }
}

private struct IconSidebarLabelSource: ViewModifier {
    let title: String?
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .onHoverTracking { isHovering = $0 }
            .anchorPreference(key: IconSidebarLabelKey.self, value: .bounds) { anchor in
                guard isHovering, let title else { return nil }
                return IconSidebarLabel(title: title, anchor: anchor)
            }
    }
}

extension View {
    /// Shows `title` beside this icon sidebar control while the pointer is on it; nil shows nothing.
    func iconSidebarLabel(_ title: String?) -> some View { modifier(IconSidebarLabelSource(title: title)) }
}

/// Draws that name in the window, over the page, which the 52 pt sidebar itself cannot.
struct IconSidebarLabelOverlay: View {
    let label: IconSidebarLabel?
    @Environment(\.nookSettings) private var settings
    @ObservedObject private var drag = NookDragSessionManager.shared

    private static let limit = 48

    var body: some View {
        GeometryReader { proxy in
            if let label, !drag.isDragging {
                let cell = proxy[label.anchor]
                let onRight = settings.sidebarPosition == .right
                ZStack(alignment: .topLeading) {
                    Color.clear
                    Text(label.title.count > Self.limit ? String(label.title.prefix(Self.limit)) + "…" : label.title)
                        .font(NookDesign.Font.body)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, NookDesign.Spacing.md)
                        .padding(.vertical, NookDesign.Spacing.sm)
                        .nookGlassSurface(in: NookDesign.Radius.shape(NookDesign.Tab.radius))
                        .alignmentGuide(.leading) { size in onRight ? size.width - cell.minX + NookDesign.Spacing.md : -(cell.maxX + NookDesign.Spacing.md) }
                        .alignmentGuide(.top) { size in size.height / 2 - cell.midY }
                }
                // It stands still while what is beside it opens and closes.
                .transaction { $0.animation = nil }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
