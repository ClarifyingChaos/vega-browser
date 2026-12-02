// Licensed under GPL-3.0. See LICENSE.
//
//  SpacesSideBarView.swift
//  Nook
//
//  Created by Maciek Bagiński on 30/07/2025.
//  Refactored by Aether on 15/11/2025.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers
import Sparkle
import NookDesign
import NookSettings
import NookTabsCore
import NookWeb
import NookUI

struct SpacesSideBarView: View {
    @Environment(\.windowButtonsAway) private var buttonsAway
    @Environment(\.menuBarCover) private var menuBarCover
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookBaseColorScheme) private var baseColorScheme
    @Environment(WindowRegistry.self) private var windowRegistry
    @Environment(\.nookSettings) var nookSettings
    @Environment(CommandPalette.self) var commandPalette
    @Environment(TabOrganizerManager.self) var tabOrganizerManager

    // Hover states
    @State private var isSidebarHovered: Bool = false
    @State private var isMenuButtonHovered = false
    @State private var isDownloadsHovered = false
    @State private var showDownloadsMenu = false
    @State private var animateDownloadsMenu: Bool = false
    @State private var showThemeEditor = false

    var body: some View {
        sidebarContent
            .marksSidebarEdge()
            // The parts outside the space pages: title row, address bar, bottom bar and the icon sidebar.
            .sidebarPalette(for: windowState.isIncognito ? nil : windowState.spaceID.flatMap { tabs.space($0) })
            .contentShape(Rectangle())
            // Through a panel's cover: a hidden sidebar is held open by this.
            .onHoverTracking(throughCover: true) { state in
                guard state != isSidebarHovered else { return }
                isSidebarHovered = state
                windowState.sidebarHoverCount += state ? 1 : -1
            }
            .onDisappear {
                guard isSidebarHovered else { return }
                isSidebarHovered = false
                windowState.sidebarHoverCount -= 1
            }
            // The list's empty part has the sidebar's menu; the bars and cards around it have their own or none.
            .vegaNoContextMenu()
            // Beside the sidebar, low down, so the panel covers the page rather than the tabs.
            .vegaPopover(
                isPresented: $showThemeEditor
            ) {
                if let space = themeableSpace {
                    SpaceThemeEditor(space: space)
                        .environment(tabs)
                }
            }
    }

    /// The window's space when it can take a theme: not a private window, not the Agent space.
    private var themeableSpace: SpaceRecord? {
        guard !windowState.isIncognito, let spaceID = windowState.spaceID,
              let space = tabs.space(spaceID), !space.isAgent else { return nil }
        return space
    }

    // MARK: - Main Content

    private var sidebarContent: some View {
        ZStack {
            // The library floats over the window (`LibraryOverlay`), so the sidebar keeps its content.
            if windowState.spaceDraftTheme != nil {
                SpaceCreationSidebar()
                    .padding(.top, NookDesign.Spacing.sidebarTop)
                    .transition(.opacity)
            } else if nookSettings.sidebarIconsOnly {
                IconSidebar(onNewSpace: showSpaceCreationDialog, listMenu: { AnyView(sidebarContextMenu) })
                    // Dragging needs to know where the sidebar is, as in the full one.
                    .background(
                        GeometryReader { geo in
                            Color.clear
                                .onAppear { updateSidebarScreenFrame(geo) }
                                .onChange(of: geo.frame(in: .global)) { _, _ in updateSidebarScreenFrame(geo) }
                        }
                    )
                    .transition(.opacity)
            } else {
                mainSidebarContent
                    .transition(.opacity)
            }
        }
    }

    @ObservedObject private var dragSession = NookDragSessionManager.shared
    @State private var downloadMenuTracking = false
    @State private var downloadDragging = false

    private var mainSidebarContent: some View {
        return VStack(spacing: NookDesign.Spacing.sectionGap) {
            // Header (URL bar and its anchored suggestions)
            SidebarHeader(isSidebarHovered: isSidebarHovered)
                .environmentObject(browserManager)
                .environment(windowState)
                .zIndex(10)

            // Spaces page view with draggable spacer
            ZStack {
                spacesPageView
                    .zIndex(1)

                // Bottom spacer for window dragging
                Color.clear
                    .contentShape(Rectangle())
                    .conditionalWindowDrag()
                    .frame(minHeight: NookDesign.Size.bottomBar)
                    .zIndex(0)
            }
            .vegaContextMenu { sidebarContextMenu }

            // FORK: the space's notes (Arc-style).
            NotesSection()
                .environment(windowState)

            // Downloads menu hover overlay
            if showDownloadsMenu, !browserManager.downloadManager.recentDownloads.isEmpty {
                downloadsMenuOverlay
            }

            // Update notification
            SidebarUpdateNotification(downloadsMenuVisible: showDownloadsMenu)
                .environmentObject(browserManager)
                .environment(windowState)
                .padding(.horizontal, NookDesign.Spacing.sidebarInset)
                .padding(.bottom, NookDesign.Spacing.sidebarInset)

            SidebarWhatsNewCard()
                .environmentObject(browserManager)
                .environment(windowState)
                .padding(.horizontal, NookDesign.Spacing.sidebarInset)
                .padding(.bottom, NookDesign.Spacing.sidebarInset)

            // Video left playing in another tab, directly above the media controls. The icon sidebar has its own cell:
            // drawn there as well, this one showed as a slim pill and took the drag's drop zone.
            if !windowState.showsIconSidebar(nookSettings) {
                SidebarPiPView()
                    .environmentObject(browserManager)
                    .environment(windowState)
            }

            if !windowState.isIncognito, let agent = tabs.agentSpaceID, windowState.spaceID != agent,
               !tabs.displayOrder(inSpace: agent).isEmpty {
                AgentSpaceRow(tabCount: tabs.displayOrder(inSpace: agent).count, busy: tabs.agentCallsInFlight > 0) {
                    withAnimation(NookDesign.Motion.standard) { tabs.setSpace(agent, in: windowState) }
                }
                .padding(.horizontal, NookDesign.Spacing.sidebarInset)
            }

            // FORK: the password manager's "Save password?".
            SavePasswordBar()
                .environment(windowState)

            // FORK: Arc's Cast, as a bar in the sidebar.
            if windowState.isCastBarVisible {
                CastBar()
                    .environment(windowState)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            // Media controls. Hides itself while the video is showing above it.
            MediaControlsView()
                .environmentObject(browserManager)
                .environment(windowState)

            // Bottom bar (menu, spaces indicators, new space)
            SidebarBottomBar(
                isMenuButtonHovered: $isMenuButtonHovered,
                onMenuTap: handleMenuTap,
                onNewSpaceTap: showSpaceCreationDialog,
                onMenuHover: handleMenuHover
            )
            .environmentObject(browserManager)
            .environment(windowState)
        }
        // Room for the title row, which shares its line with the window buttons on whichever side the sidebar is.
        .padding(.top, NookDesign.Spacing.sidebarTop + menuBarCover)
        .overlay(alignment: .topLeading) {
            titleRow
                .frame(height: NookDesign.Spacing.sidebarTop)
                .padding(.top, menuBarCover)
                // FORK: Arc's reload button ends 6 pt from the edge.
                .padding(.leading, nookSettings.sidebarPosition == .left ? buttonsRoom : 6)
                .padding(.trailing, nookSettings.sidebarPosition == .left ? 6 : buttonsRoom)
        }
        .padding(.bottom, 5) // FORK: Arc's bottom bar ends 9 pt from the window edge (40 pt bar, 32 pt buttons)
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear {
                        updateSidebarScreenFrame(geo)
                    }
                    .onChange(of: geo.frame(in: .global)) { _, _ in
                        updateSidebarScreenFrame(geo)
                    }
            }
        )
    }

    /// What the title row leaves for the window buttons; with them away, as far in as the address bar below.
    private var buttonsRoom: CGFloat {
        buttonsAway ? NookDesign.Spacing.sidebarInset : NookDesign.SidebarChrome.trafficLightsInset
    }

    private func updateSidebarScreenFrame(_ geo: GeometryProxy) {
        let frame = geo.frame(in: .global)
        guard let window = windowState.window ?? NSApp.windows.first(where: { $0.isVisible }),
              let contentView = window.contentView else { return }
        let appKitY = contentView.bounds.height - frame.maxY
        let bottomLeft = NSPoint(x: frame.origin.x, y: appKitY)
        let screenBottomLeft = window.convertPoint(toScreen: bottomLeft)
        dragSession.sidebarScreenFrame = CGRect(
            x: screenBottomLeft.x,
            y: screenBottomLeft.y,
            width: frame.width,
            height: frame.height
        )
    }

    // MARK: - Spaces Page View

    private var spacesPageView: some View {
        let spaces = tabs.switchableSpaces(for: windowState)

        return Group {
            if spaces.isEmpty {
                emptyStateView
            } else {
                spacesContent(spaces: spaces)
            }
        }
    }

    private func spacesContent(spaces: [SpaceRecord]) -> some View {
        // A deleted (or private-window) space falls back to the first one still here.
        let selection = Binding<UUID> {
            spaces.first { $0.id == windowState.spaceID }?.id ?? spaces[0].id
        } set: { newID in
            tabs.setSpace(newID, in: windowState)
        }

        return PageView(selection: selection) {
            ForEach(spaces) { space in
                makeSpaceView(for: space)
            }
        }
        .pageViewStyle(.scroll)
        // While the library is out the swipe is its own; the spaces under it stay put.
        .pageSwipeEnabled(!windowState.isSidebarMenuVisible)
        // Pulling past the first space draws the library out on its Spaces page, as in Arc.
        .onPageOverscrollLeading { pull in
            guard !windowState.isIncognito else { return }
            switch pull {
            case .changed(let distance):
                if windowState.libraryDrag == nil, distance > 0 { windowState.sidebarMenuSelectedTab = .spaces }
                // Nil, not zero, once the pull is back home: a held zero would pin the library shut.
                windowState.libraryDrag = distance > 0 ? distance : nil
            case .ended(let distance, let velocity):
                LibraryMotion.release(windowState, distance: distance, velocity: velocity, width: LibraryMotion.width(
                    for: .spaces,
                    windowWidth: windowState.window?.contentView?.bounds.width ?? .greatestFiniteMagnitude
                ))
            }
        }
        // The space dots follow the swipe, as Arc's do.
        .onPageSwipe { position in
            guard let position, let from = position.from.base as? UUID, let to = position.to.base as? UUID else {
                withAnimation(NookDesign.Motion.pageSettle) { windowState.spaceSwipe = nil }
                return
            }
            windowState.spaceSwipe = SpaceSwipe(from: from, to: to, progress: position.progress)
        }
        .contentShape(Rectangle())
        // Pages are cached hosting views; a different set of spaces needs new pages.
        .id(spaces.map(\.id))
        .onAppear {
            if !spaces.contains(where: { $0.id == windowState.spaceID }) {
                tabs.setSpace(spaces[0].id, in: windowState)
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: NookDesign.Spacing.xl) {
            NookSymbol("square.grid.2x2", size: 60)
                .font(NookDesign.Font.hero)
                .foregroundColor(.secondary)
            VStack(spacing: NookDesign.Spacing.md) {
                Text("No Spaces")
                    .font(NookDesign.Font.heading)
                    .fontWeight(.semibold)
                Text("Create a space to start browsing")
                    .font(NookDesign.Font.bodyRegular)
                    .foregroundColor(.secondary)
            }
            Button(action: showSpaceCreationDialog) {
                Label("Create Space", nookIcon: "plus")
            }
            .buttonStyle(.vegaProminent)
        }
        .padding()
    }

    // MARK: - Downloads Menu

    private var downloadsMenuOverlay: some View {
        SidebarMenuHoverDownloads(isVisible: animateDownloadsMenu)
            // FORK: a drag out of the list keeps it up until the button is released; the drag's source
            // view would otherwise be removed a second after the pointer left it.
            .onReceive(NotificationCenter.default.publisher(for: .downloadDragBegan)) { _ in
                downloadDragging = true
                Task { @MainActor in
                    while NSEvent.pressedMouseButtons & 1 != 0 { try? await Task.sleep(for: .milliseconds(200)) }
                    downloadDragging = false
                    if !isDownloadsHovered { hideMenuAfterDelay() }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in downloadMenuTracking = true }
            .onReceive(NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)) { _ in
                downloadMenuTracking = false
                if !isDownloadsHovered { hideMenuAfterDelay() }
            }
            .onHoverTracking { isHovered in
                isDownloadsHovered = isHovered
                if isHovered {
                    showDownloadsMenu = true
                    animateDownloadsMenu = true
                } else {
                    hideMenuAfterDelay()
                }
            }
    }

    // MARK: - Context Menu

    private var sidebarContextMenu: some View {
        Group {
            Button {
                commandPalette.open()
            } label: {
                Label("New Tab", nookIcon: "plus")
            }

            Button {
                if let spaceID = windowState.spaceID {
                    tabs.createFolderForRename(in: .tabs(spaceID: spaceID), after: nil)
                }
            } label: {
                Label("New Folder", nookIcon: "folder.badge.plus")
            }

            // FORK: features that otherwise live only in the menu bar.
            VegaMenuDivider()
            Button { EaselManager.shared.newEasel() } label: { Label("New Easel", nookIcon: "scribble.variable") }
            Button { browserManager.openLibrary(.easels) } label: { Label("Show Easels", nookIcon: "square.grid.2x2") }
            if !windowState.isIncognito {
                Button { browserManager.shareSpace() } label: { Label("Share Space…", nookIcon: "square.and.arrow.up") }
                OtherMacsTabsMenu()
            }

            if themeableSpace != nil {
                VegaMenuDivider()

                Button {
                    showThemeEditor = true
                } label: {
                    Label("Edit Theme Color…", systemImage: "paintpalette")
                }
            }

            // The full sidebar has these on its plus button, the icon one has no such button.
            if nookSettings.sidebarIconsOnly {
                VegaMenuDivider()
                VegaMenu("Create") {
                    CreateMenuItems(onNewSpace: showSpaceCreationDialog)
                        .environmentObject(browserManager)
                        .environment(tabs)
                        .environment(windowState)
                        .environment(commandPalette)
                }
                if nookSettings.showAIAssistant {
                    Button("Toggle AI Assistant", nookIcon: "message") { browserManager.toggleAISidebar(for: windowState) }
                        .vegaShortcut("toggle_ai_assistant")
                }
            }

            VegaMenuDivider()

            VegaMenu {
                ForEach(SidebarPosition.allCases) { position in
                    Toggle(isOn: Binding(
                        get: { nookSettings.sidebarPosition == position },
                        set: { _ in nookSettings.sidebarPosition = position }
                    )) {
                        Label(position.displayName, systemImage: position.icon)
                    }
                }
            } label: {
                Label("Position", systemImage: nookSettings.sidebarPosition.icon)
            }
        }
    }

    // MARK: - Helper Functions

    private func handleMenuTap() {
        LibraryMotion.present(windowState)
    }

    private func handleMenuHover(_ isHovered: Bool) {
        if isHovered {
            CaptureLibrary.shared.prepareRecent()
            showDownloadsMenu = true
            animateDownloadsMenu = true
        } else {
            hideMenuAfterDelay()
        }
    }

    private func hideMenuAfterDelay() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            // FORK: not while a context menu is open on a download row; the pointer is on the menu,
            // not the list, and hiding the list would close the menu with it.
            if !isMenuButtonHovered, !isDownloadsHovered, !downloadMenuTracking, !downloadDragging {
                animateDownloadsMenu = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    showDownloadsMenu = false
                }
            }
        }
    }

    @ViewBuilder
    private func makeSpaceView(for space: SpaceRecord) -> some View {
        VStack(spacing: 0) {
            if !windowState.isIncognito {
                ResizableSpaceFavorites(spaceID: space.id)
                .environmentObject(browserManager)
                .environment(tabs)
                .environment(windowState)
                .environment(windowRegistry)
                .environment(\.nookSettings, nookSettings)
                .padding(.horizontal, NookDesign.Spacing.sidebarInset)
                .padding(.bottom, NookDesign.Spacing.sectionGap)
            }

            SpaceView(
                spaceID: space.id,
                isActive: windowState.spaceID == space.id,
                isSidebarHovered: $isSidebarHovered,
                onNewSpace: showSpaceCreationDialog
            )
            // Pages are separate hosting views and inherit nothing; a split row needs `tabs`.
            .environmentObject(browserManager)
            .environment(tabs)
            .environment(\.tabActions, browserManager)
            .environment(windowState)
            .environment(windowRegistry)
            .environment(commandPalette)
            .environment(tabOrganizerManager)
            .environment(\.nookSettings, nookSettings)
            .environmentObject(browserManager.gradientColorManager)
            .environmentObject(browserManager.splitManager)
            .id(space.id)
            Spacer()
        }
        .modifier(SpaceThemeScope(spaceID: space.id, isIncognito: windowState.isIncognito, base: baseColorScheme))
        .environment(tabs)
    }

    /// The sidebar toggle beside the traffic lights, then back, forward and reload at the
    /// trailing edge unless the URL bar mode has them.
    private var titleRow: some View {
        // The profile picture, then the history buttons, drop out of a sidebar dragged too narrow for them.
        ViewThatFits(in: .horizontal) {
            titleRow(showsHistory: true)
            titleRow(showsHistory: true, showsProfile: false)
            titleRow(showsHistory: false)
        }
    }

    /// Toggle then history from the window buttons outwards, so a sidebar on the right mirrors one on the left.
    private func titleRow(showsHistory: Bool, showsProfile: Bool = true) -> some View {
        let onRight = nookSettings.sidebarPosition == .right
        let history = showsHistory && !nookSettings.topBarAddressView
        return HStack(spacing: NookDesign.SidebarChrome.gap) {
            if !onRight { sidebarToggle }
            if !onRight, showsProfile { profileButton }
            if onRight, history { historyButtons(reloadFirst: true) }
            Spacer(minLength: 0)
            if !onRight, history { historyButtons(reloadFirst: false) }
            if onRight, showsProfile { profileButton }
            if onRight { sidebarToggle }
        }
    }

    private var profileButton: some View {
        ProfileButton()
            .environmentObject(browserManager)
            .environment(windowState)
            .environment(tabs)
    }

    private var sidebarToggle: some View {
        Button {
            browserManager.toggleSidebar(for: windowState)
        } label: {
            AnimatedIcon("sidebar", fallback: nookSettings.sidebarPosition == .left ? "sidebar.left" : "sidebar.right")
                .scaleEffect(x: nookSettings.sidebarPosition == .left ? 1 : -1)
        }
        .accessibilityLabel("Toggle Sidebar")
        .nookSidebarIconButtons()
        .sidebarViewMenu(nookSettings)
    }

    private func historyButtons(reloadFirst: Bool) -> some View {
        SidebarHistoryButtons(reloadFirst: reloadFirst)
            .environmentObject(browserManager)
            .environment(windowState)
    }

    // MARK: - Dialogs

    /// Opens Create a Space in the sidebar, with a random preset previewing in the window.
    private func showSpaceCreationDialog() {
        withAnimation(NookDesign.Motion.standard) {
            windowState.isSidebarMenuVisible = false
            windowState.spaceDraftTheme = .randomPreset()
        }
    }


    // MARK: - Computed Properties

    private var menuTransition: AnyTransition {
        .move(edge: nookSettings.sidebarPosition == .left ? .leading : .trailing)
            .combined(with: .opacity)
    }
}

/// The Agent space while the window shows another: a click opens it, and the icon pulses while a
/// tool call runs.
private struct AgentSpaceRow: View {
    let tabCount: Int
    let busy: Bool
    let toggle: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: NookDesign.Tab.iconInset) {
                Image(systemName: "sparkles")
                    .font(.system(size: NookDesign.Size.rowGlyph, weight: .medium))
                    .foregroundStyle(NookDesign.Surface.agentGradient)
                    .frame(width: NookDesign.Size.favicon)
                    .nookPulse(while: busy)
                Text("Agent · \(tabCount) \(tabCount == 1 ? "tab" : "tabs")")
                    .font(NookDesign.Font.body)
                Spacer(minLength: 0)
            }
            .foregroundStyle(isHovering ? .secondary : .tertiary)
            .padding(.leading, NookDesign.Tab.iconInset)
            .padding(.trailing, NookDesign.Tab.textInset)
            .frame(height: NookDesign.Tab.height)
            .background(isHovering ? NookDesign.Surface.fill : Color.clear)
            .clipShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
            .contentShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
        }
        .buttonStyle(.plain)
        .onHoverTracking { hovering in
            withAnimation(NookDesign.Motion.hover(hovering)) { isHovering = hovering }
        }
    }
}

/// Observe width inside the cached page rather than rebuilding the paging controller.
private struct ResizableSpaceFavorites: View {
    @Environment(BrowserWindowState.self) private var windowState
    let spaceID: UUID

    var body: some View {
        PinnedGrid(width: windowState.sidebarContentWidth, spaceID: spaceID)
    }
}

/// The color scheme the window had before the current space's theme forced one on its chrome.
private struct BaseColorSchemeKey: EnvironmentKey { static let defaultValue: ColorScheme? = nil }

extension EnvironmentValues {
    var nookBaseColorScheme: ColorScheme? {
        get { self[BaseColorSchemeKey.self] }
        set { self[BaseColorSchemeKey.self] = newValue }
    }
}

/// The paging host caches its content; observe theme edits inside each cached page. Each page
/// takes its own space's forced scheme, so a neighbour mid-swipe is not drawn in the current one's.
private struct SpaceThemeScope: ViewModifier {
    @Environment(TabsController.self) private var tabs
    let spaceID: UUID
    let isIncognito: Bool
    let base: ColorScheme?

    func body(content: Content) -> some View {
        let space = tabs.space(spaceID)
        let theme = isIncognito || space?.isAgent == true ? nil : space?.theme
        content
            // Inside the forced scheme below, which decides whether the light colours apply.
            .sidebarPalette(for: isIncognito ? nil : space)
            .environment(\.nookUsesDefaultSpaceTheme, space?.theme == nil)
            .transformEnvironment(\.colorScheme) { scheme in
                switch theme?.mode {
                case .light?: scheme = .light
                case .dark?: scheme = .dark
                case .auto?, nil: if let base { scheme = base }
                }
            }
    }
}
