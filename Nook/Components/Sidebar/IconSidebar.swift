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
    let onNewSpace: () -> Void

    @EnvironmentObject private var browserManager: BrowserManager
    @EnvironmentObject private var hoverManager: HoverSidebarManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(CommandPalette.self) private var commandPalette
    @Environment(WindowRegistry.self) private var windowRegistry
    @Environment(TabsController.self) private var tabs
    @Environment(\.nookSettings) private var settings
    @Environment(\.nookSidebarPalette) private var palette

    /// Room for the three window buttons stacked at the top (14 pt each, 11 pt apart, from 16 pt down).
    private static let buttonsHeight: CGFloat = 82
    fileprivate static let flyoutWidth: CGFloat = 247   // the full sidebar's default width, for its rows
    private static let flyoutHeight: CGFloat = 420
    private static let favoriteWidth: CGFloat = 48

    /// The list open beside its cell, one at a time.
    private enum Flyout: Equatable { case favorites, spaces, media, password, news, notes, cast, downloads }
    @State private var flyout: Flyout?
    @State private var passwords = PasswordPrompter.shared
    @State private var notes = NoteStore.shared
    /// The last background page heard playing, so its controls stay after a pause.
    @State private var mediaID: UUID?
    @State private var swipe = SwipeWatch()
    /// Where the pointer is while recent downloads hang off the Library cell.
    @State private var isOverLibrary = false
    @State private var isOverDownloads = false
    @ObservedObject private var drag = NookDragSessionManager.shared

    var body: some View {
        VStack(spacing: NookDesign.Spacing.rowGap) {
            IconCell(title: "Hide Sidebar", height: NookDesign.Size.iconButton, action: { browserManager.toggleSidebar(for: windowState) }) {
                NookSymbol("sidebar.left", size: NookDesign.Size.favicon)
            }
            .sidebarViewMenu(settings)
            // The toolbar has its own when the address bar is in the page.
            if !settings.topBarAddressView {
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
            if tabs.selectedSession(in: windowState)?.blockedPopup != nil, !settings.topBarAddressView {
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
        .onAppear {
            swipe.start { step in turnSpace(step) }
            // A video docked in the full sidebar has no place here.
            browserManager.sidebarPiPSidebarHidden(in: windowState)
        }
        .onChange(of: playingElsewhere, initial: true) { _, id in if let id { mediaID = id } }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, Self.buttonsHeight)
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
        // There even when empty, to drop the first one on; a private window has none, as in the full sidebar.
        if !windowState.isIncognito {
            // The favorite on the page stands in the folder's place.
            let shown = items.first { $0.id == tabs.selectedItemID(in: windowState) }
            dropCell("Favorites", zone: .favorites(spaceID: spaceID), drop: { id in
                dropGroup(id) { tabs.dropOnFavorites(id, spaceID: spaceID, index: items.count) }
            }) {
                IconCell(title: "Favorites", selected: shown != nil, labelled: false, action: { flyout = .favorites }) {
                    if let shown { favicon(shown) } else { FourSparkles().frame(width: FourSparkles.side, height: FourSparkles.side) }
                }
            }
            .beside(tint: panel, isPresented: presenting(.favorites), onRight: onRight) {
                // As wide as its tiles, so the space around them is the same on both sides.
                let columns = items.isEmpty ? 4 : min(4, max(items.count, 2))
                let width = CGFloat(columns) * Self.favoriteWidth + CGFloat(columns - 1) * NookDesign.Spacing.favoriteGap
                flyoutList(title: "Favorites", width: width + NookDesign.Spacing.md * 2) {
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
                                    FlyoutButton(selected: shown?.id == item.id, action: { choose(item.id) }) {
                                        favicon(item).frame(maxWidth: .infinity).frame(height: NookDesign.Size.favoriteTile)
                                            .background(Color.white.opacity(0.14), in: NookDesign.Radius.shape(NookDesign.Radius.lg))
                                            .overlay(NookDesign.Radius.shape(NookDesign.Radius.lg).strokeBorder(Color.white.opacity(0.12)))
                                    }
                                    .help(tabs.title(for: item))
                                    .accessibilityLabel(tabs.title(for: item))
                                    .contextMenu { TabContextMenu(itemID: item.id, context: .favorite) }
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
        }?.itemID
    }

    /// One cell for each card the full sidebar would be showing.
    @ViewBuilder
    private var cards: some View {
        let playing = mediaID.flatMap { tabs.session(for: $0) }
        if let playing, playing.itemID != windowState.selectedItemID, playing.hasPlayingAudio || playing.hasPlayingVideo || playing.hasAudioContent {
            card(.media, title: "Media", symbol: "speaker.wave.2.fill") { MediaControlsView() }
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
        IconCell(title: title, height: NookDesign.Size.iconButton, labelled: flyout == nil, action: { flyout = which }) {
            NookSymbol(symbol, size: NookDesign.Size.favicon)
                .overlay(alignment: .topTrailing) {
                    if marked { Circle().fill(Color.accentColor).frame(width: NookDesign.Spacing.sm, height: NookDesign.Spacing.sm) }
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

    /// The Library, with the full bottom bar's menu on a right click, its download ring, and recent downloads on hover.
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
        // The list covers what is under it from hover; this button must go on hearing the pointer.
        .onHoverTracking(throughCover: true) { isOverLibrary = $0; showDownloads() }
        // Drawn by the window beside this cell, not in a popover: there is no room under the last button for an arrow.
        .anchorPreference(key: LibraryHoverCardKey.self, value: .bounds) { anchor in
            guard flyout == .downloads else { return nil }
            return LibraryHoverCard(anchor: anchor, tint: panel, content: AnyView(
                SidebarMenuHoverDownloads(isVisible: true)
                    .padding(.vertical, NookDesign.Spacing.md)
                    .frame(width: Self.flyoutWidth)
                    .onHoverTracking(always: true) { isOverDownloads = $0; showDownloads() }
                    .environmentObject(browserManager)))
        }
        .contextMenu {
            Group {
                if settings.showAIAssistant {
                    Button("Toggle AI Assistant", nookIcon: "message") { browserManager.toggleAISidebar(for: windowState) }
                    Divider()
                }
                CreateMenuItems(onNewSpace: onNewSpace)
            }
            .environmentObject(browserManager)
            .environment(windowState)
            .environment(tabs)
            .environment(commandPalette)
        }
    }

    /// Open while the pointer is on the Library cell or the list, and a moment after, to cross between them. A held
    /// button keeps it: a download is being dragged out.
    private func showDownloads() {
        if isOverLibrary || isOverDownloads {
            // Not over the Library itself: a click opens it with the pointer still on the cell.
            if flyout == nil, !windowState.isSidebarMenuVisible, !browserManager.downloadManager.recentDownloads.isEmpty { flyout = .downloads }
            return
        }
        Task { @MainActor in
            repeat { try? await Task.sleep(for: .milliseconds(400)) } while NSEvent.pressedMouseButtons != 0
            if !isOverLibrary, !isOverDownloads, flyout == .downloads { flyout = nil }
        }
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
            IconCell(title: space.name, height: NookDesign.Size.iconButton, labelled: flyout == nil, action: { flyout = .spaces }) {
                // On the sidebar's own colour; the flyout's dark panel below keeps each space's.
                SpaceIcon(space.icon).foregroundStyle(palette?.mark ?? space.accentColor)
            }
            .spaceMenu(space)
            .beside(tint: panel, isPresented: presenting(.spaces), onRight: onRight) {
                flyoutList(title: "Spaces") {
                    ForEach(tabs.switchableSpaces(for: windowState), id: \.id) { other in
                        FlyoutButton(selected: other.id == space.id, action: {
                            flyout = nil
                            withAnimation(NookDesign.Motion.standard) { tabs.setSpace(other.id, in: windowState) }
                        }) {
                            flyoutRow(other.name) { SpaceIcon(other.icon).foregroundStyle(other.accentColor) }
                        }
                        .spaceMenu(other)
                        .environment(windowState)
                        .environment(tabs)
                    }
                    if !windowState.isIncognito {
                        FlyoutButton(action: { flyout = nil; onNewSpace() }) {
                            flyoutRow("New Space") { NookSymbol("plus.circle", size: NookDesign.Size.favicon) }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Parts

    private var onRight: Bool { settings.sidebarPosition == .right }

    /// What an opened view sits on: the space's colour, deep enough that nothing behind it shows through.
    private var panel: Color {
        .spacePanel(windowState.spaceID.flatMap { tabs.space($0) }?.accentColor ?? .gray, dark: true)
    }

    private func presenting(_ which: Flyout) -> Binding<Bool> {
        Binding(get: { flyout == which }, set: { if !$0, flyout == which { flyout = nil } })
    }

    private func choose(_ id: UUID) {
        flyout = nil
        tabs.select(id, in: windowState)
    }

    private func favicon(_ item: Item) -> some View {
        ItemFavicon(item: item, session: tabs.session(for: item.id))
            .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
            .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
    }

    private func flyoutRow<Icon: View>(_ title: String, @ViewBuilder icon: () -> Icon) -> some View {
        HStack(spacing: NookDesign.Spacing.md) {
            icon().frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
            Text(title).font(NookDesign.Font.body).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, NookDesign.Spacing.rowPadding)
        .frame(height: NookDesign.Size.row)
    }

    /// A titled list that scrolls only when it is taller than its limit.
    private func flyoutList<Rows: View>(title: String, width: CGFloat = IconSidebar.flyoutWidth, @ViewBuilder rows: () -> Rows) -> some View {
        let content = VStack(alignment: .leading, spacing: NookDesign.Spacing.rowGap) {
            Text(title).font(NookDesign.Font.captionStrong).foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, NookDesign.Spacing.rowPadding)
                .padding(.bottom, NookDesign.Spacing.xs)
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
        popover(isPresented: isPresented, arrowEdge: onRight ? .leading : .trailing) {
            content()
                .darkPanelContent()
                .presentationBackground(tint)
                .preferredColorScheme(.dark)
        }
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

/// A row or tile in one of those lists.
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

/// One cell of the icon sidebar; its title shows beside it on hover and is read out.
struct IconCell<Icon: View>: View {
    let title: String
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
        .iconSidebarLabel(labelled ? title : nil)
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
        if bare { self } else { nookGlassSurface(in: NookDesign.Radius.shape(NookDesign.Radius.lg)) }
    }

    /// The same for the cards with white text (media, cast, passwords): the site menu's dark glass.
    @ViewBuilder
    func sidebarDarkSurface<S: InsettableShape>(in shape: S, bare: Bool) -> some View {
        if bare { self } else { darkPanelContent().environment(\.colorScheme, .dark).nookGlassSurface(in: shape, tint: .black.opacity(0.22)) }
    }
}

// MARK: - The Library's recent downloads

/// The list shown while the pointer is on the Library cell, and where that cell is.
struct LibraryHoverCard {
    let anchor: Anchor<CGRect>
    let tint: Color
    let content: AnyView
}

struct LibraryHoverCardKey: PreferenceKey {
    static var defaultValue: LibraryHoverCard?
    static func reduce(value: inout LibraryHoverCard?, nextValue: () -> LibraryHoverCard?) {
        value = nextValue() ?? value
    }
}

/// That list as a card beside the cell, its bottom level with it, drawn in the window as the names are.
struct LibraryHoverOverlay: View {
    let card: LibraryHoverCard?
    @Environment(\.nookSettings) private var settings
    @Environment(BrowserWindowState.self) private var windowState

    var body: some View {
        GeometryReader { proxy in
            if let card {
                let cell = proxy[card.anchor]
                let onRight = settings.sidebarPosition == .right
                let shape = NookDesign.Radius.shape(NookDesign.Radius.xl)
                ZStack(alignment: .topLeading) {
                    Color.clear.allowsHitTesting(false)
                    card.content
                        .darkPanelContent()
                        .environment(\.colorScheme, .dark)
                        .background(card.tint, in: shape)
                        .overlay(shape.strokeBorder(Color.white.opacity(0.14), lineWidth: NookDesign.Size.hairlineWidth))
                        .nookElevation(.floating)
                        .environment(\.nookAboveHoverCover, true)
                        // Rows under the card would light up as the pointer crossed it.
                        .onAppear { HoverCover.set(true, in: windowState.window as? NSWindow) }
                        .onDisappear { HoverCover.set(false, in: windowState.window as? NSWindow) }
                        .alignmentGuide(.leading) { size in onRight ? size.width - cell.minX + NookDesign.Spacing.md : -(cell.maxX + NookDesign.Spacing.md) }
                        .alignmentGuide(.top) { size in size.height - cell.maxY }
                }
            }
        }
        .ignoresSafeArea()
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
                        .environment(\.colorScheme, .dark)
                        .foregroundStyle(.white)
                        .nookGlassSurface(in: NookDesign.Radius.shape(NookDesign.Radius.md), tint: .black.opacity(0.35))
                        .alignmentGuide(.leading) { size in onRight ? size.width - cell.minX + NookDesign.Spacing.md : -(cell.maxX + NookDesign.Spacing.md) }
                        .alignmentGuide(.top) { size in size.height / 2 - cell.midY }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
