// Licensed under GPL-3.0. See LICENSE.
//
//  WindowView.swift
//  Nook
//
//  Created by Maciek Bagiński on 30/07/2025.
//  Updated by Aether Aurelia on 15/11/2025.
//

import AppKit
import SwiftUI
import NookDesign
import NookTabsCore
import NookWeb
import NookUI
import NookSettings

/// Main window view that orchestrates the browser UI layout
struct WindowView: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(CommandPalette.self) private var commandPalette
    @Environment(WindowRegistry.self) private var windowRegistry
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(AIService.self) private var aiService
    @Environment(TabOrganizerManager.self) private var tabOrganizerManager
    @Environment(\.nookSettings) var nookSettings
    @Environment(\.openSettings) private var openSettings
    @StateObject private var hoverSidebarManager = HoverSidebarManager()
    // FORK: where the floating chat card was dragged to, for this window while it is open.
    @State private var floatingChatOffset: CGSize = .zero
    @State private var floatingChatBase: CGSize = .zero
    @State private var floatingChatDragging: Bool?
    @State private var floatingChatTop: CGFloat = 0
    @Environment(\.colorScheme) var colorScheme

    /// How far the docked chat reaches in from the right: what floats over the page's top corner stays left of it.
    private var chatOnRight: CGFloat {
        windowState.isSidebarAIChatVisible && !nookSettings.aiChatFloating ? windowState.aiSidebarWidth : 0
    }

    var body: some View {
        ZStack {
            WindowBackground()
                .vegaContextMenu {
                    Button("Space Settings...") {
                        SettingsNavigation.shared.currentSettingsTab = .spaces
                        openSettings()
                    }
                    .disabled(windowState.spaceID.flatMap { tabs.space($0) } == nil)
                }

            // The library sits on the window background; the browser slides off it, as in Arc.
            // In its own view, so a swipe re-renders the push and not this whole window.
            // The window buttons sit in the sidebar's header, so they come and go with it, and
            // with the library while it is out (the container knows how far that is).
            LibraryPushContainer(
                lightsVisible: windowState.isSidebarVisible || hoverSidebarManager.isOverlayVisible || nookSettings.topBarAddressView, // FORK: the toolbar has room for them
                // FORK: in the hover panel the buttons sit inside it, as in Arc (the panel is inset 8 pt).
                lightsShift: !windowState.isSidebarVisible && hoverSidebarManager.isOverlayVisible
                    ? CGSize(width: nookSettings.sidebarPosition == .left ? NookDesign.Spacing.md : -NookDesign.Spacing.md,
                             height: NookDesign.Spacing.md) : .zero) {
                SidebarWebViewStack()
            }
            .environmentObject(browserManager)
            .environment(windowState)

            // Hover-reveal Sidebar overlay (slides in over web content)
            SidebarHoverOverlayView()
                .environmentObject(hoverSidebarManager)
                .environment(windowState)

            CommandPaletteView()
            DialogView()

            // Peek overlay for external link previews
            PeekOverlayView()

            // Find bar - always rendered (24/7), visibility controlled via opacity
            FindBarView(findManager: browserManager.findManager)
                .padding(.trailing, chatOnRight)
                .zIndex(10000)

        }

        .overlayPreferenceValue(DownloadsButtonAnchorKey.self) { anchor in
            DownloadFlightOverlay(target: anchor)
                .zIndex(8000)
        }
        .overlayPreferenceValue(PopupFlagAnchorKey.self) { anchor in
            PopupNoticeOverlay(anchor: anchor, hover: hoverSidebarManager)
        }
        .overlayPreferenceValue(ExtensionLibraryAnchorKey.self) { anchor in
            ExtensionLibraryOverlay(anchor: anchor, hover: hoverSidebarManager)
                .zIndex(9000)
        }
        .overlay { BoostOverlay().zIndex(9500) }
        // Control-Tab's card of recent tabs.
        .overlay {
            TabSwitcherOverlay()
                .environment(windowState)
                .environment(tabs)
                .animation(NookDesign.Motion.quick, value: windowState.tabSwitcher == nil)
                .zIndex(9700)
        }
        // A download opened in place, in the window that is in front.
        .overlay {
            if let download = browserManager.downloadManager.previewing,
               windowRegistry.activeWindowId == windowState.id {
                DownloadPreviewOverlay(downloads: browserManager.downloadManager, download: download)
                    .zIndex(9600)
            }
        }

        .overlayPreferenceValue(IconSidebarLabelKey.self) { label in
            IconSidebarLabelOverlay(label: label)
                .zIndex(7100)
        }
        .overlayPreferenceValue(FavoritePreviewAnchorKey.self) { anchor in
            FavoritePreviewOverlay(anchor: anchor)
                .zIndex(7000)
        }
        .overlayPreferenceValue(TabHoverAnchorKey.self) { anchors in
            PagePreviewOverlay(anchors: anchors)
                .environment(browserManager.tabs)
                .environment(windowState)
                .zIndex(6900)
        }
        // System notification toasts - top trailing corner
        .overlay(alignment: .topTrailing) {
            VStack(spacing: 8) {
                // Tab closure toast
                if browserManager.showTabClosureToast && browserManager.tabClosureToastCount > 0 {
                    TabClosureToast()
                }

                // Tidy Downloads rename, in the window it started from
                if let tidied = browserManager.downloadManager.lastTidied,
                   windowRegistry.activeWindowId == windowState.id {
                    TidyDownloadToast(download: tidied, downloads: browserManager.downloadManager)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))
                }

                // A capture just taken
                if let capture = CaptureLibrary.shared.latest, windowRegistry.activeWindowId == windowState.id {
                    CaptureToast(
                        capture: capture,
                        accent: browserManager.accentColor,
                        onOpen: {
                            CaptureLibrary.shared.dismissLatest()
                            browserManager.openLibrary(.media)
                        }
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))
                }

                // Copy URL toast
                if windowState.isShowingCopyURLToast {
                    CopyURLToast(title: windowState.copyToastText)
                        .environment(windowState)
                }
                
                let opened = windowState.backgroundOpened.filter { browserManager.tabs.item($0) != nil }
                if let id = opened.last, !hoverSidebarManager.isOverlayVisible,
                   let item = browserManager.tabs.item(id) {
                    BackgroundTabToast(
                        item: item, title: browserManager.tabs.title(for: item),
                        count: opened.count
                    ) {
                        browserManager.tabs.select(id, in: windowState)
                        windowState.backgroundOpened = []
                    }
                }

                // Shortcut conflict toast
                if windowState.isShowingShortcutConflictToast,
                   let conflictInfo = windowState.shortcutConflictInfo
                {
                    ShortcutConflictToast(
                        shortcut: conflictInfo.keyCombination.displayString,
                        websiteName: conflictInfo.websiteName,
                        nookActionName: conflictInfo.nookActionName
                    )
                        .environment(windowState)
                }
            }
            .padding(10)
            // Animate toast insertions/removals
            .animation(.smooth(duration: 0.25), value: browserManager.showTabClosureToast)
            .animation(.smooth(duration: 0.25), value: windowState.isShowingCopyURLToast)
            .animation(.smooth(duration: 0.25), value: browserManager.downloadManager.lastTidied?.id)
            .animation(.smooth(duration: 0.25), value: windowState.isShowingShortcutConflictToast)
            .animation(.smooth(duration: 0.25), value: windowState.backgroundOpened.isEmpty)
        }
        // Zoom control popup - separate from system toasts
        .overlay(alignment: .topTrailing) {
            if browserManager.shouldShowZoomPopup {
                ZoomPopupView(
                    zoomManager: browserManager.zoomManager,
                    onZoomIn: { browserManager.zoomInCurrentTab() },
                    onZoomOut: { browserManager.zoomOutCurrentTab() },
                    onZoomReset: { browserManager.resetZoomCurrentTab() },
                    onDismiss: { browserManager.shouldShowZoomPopup = false }
                )
                .transition(.scale(scale: 0.0, anchor: .top))
                .animation(.spring(response: 0.5, dampingFraction: 0.8), value: browserManager.shouldShowZoomPopup)
                .onTapGesture {
                    browserManager.shouldShowZoomPopup = false
                }
                .padding([.horizontal, .bottom], 10)
                // Below the find bar while it is open: both sit at the top right.
                .padding(.top, browserManager.findManager.isFindBarVisible ? 68 : 10)
                .padding(.trailing, chatOnRight)
            }
        }
        // Lifecycle management
        .onAppear {
            browserManager.openSettingsAction = openSettings
            hoverSidebarManager.attach(browserManager: browserManager)
            hoverSidebarManager.windowRegistry = windowRegistry
            hoverSidebarManager.nookSettings = nookSettings
            hoverSidebarManager.start()
            applyAccent(spaceAccentHex)
        }
        .onDisappear {
            hoverSidebarManager.stop()
        }
        // Handle shortcut conflict notifications
        .onReceive(NotificationCenter.default.publisher(for: .shortcutConflictDetected)) { notification in
            if let conflictInfo = notification.userInfo?["conflictInfo"] as? ShortcutConflictInfo,
               conflictInfo.windowId == windowState.id {
                windowState.shortcutConflictInfo = conflictInfo
                windowState.isShowingShortcutConflictToast = true
                
                // Auto-dismiss after 1.5 seconds (slightly longer than the 1s timeout)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    if windowState.shortcutConflictInfo?.timestamp == conflictInfo.timestamp {
                        windowState.isShowingShortcutConflictToast = false
                    }
                }
            }
        }
        // Handle shortcut conflict dismissal
        .onReceive(NotificationCenter.default.publisher(for: .shortcutConflictDismissed)) { notification in
            if let windowId = notification.userInfo?["windowId"] as? UUID,
               windowId == windowState.id {
                windowState.isShowingShortcutConflictToast = false
            }
        }
        // The app-wide accent follows the active window's space.
        // Keep the shared accent available to controls outside this window.
        .onChange(of: spaceAccentHex) { _, hex in applyAccent(hex) }
        .onChange(of: windowRegistry.activeWindowId) { _, _ in applyAccent(spaceAccentHex) }
        .onChange(of: windowAccent, initial: true) { _, _ in shareAccent() }
        .onChange(of: windowRegistry.activeWindowId) { _, _ in shareAccent() }
        // Handle organize tabs notification from keyboard shortcut manager
        .onReceive(NotificationCenter.default.publisher(for: .organizeTabsRequested)) { _ in
            guard windowRegistry.activeWindow?.id == windowState.id,
                  let spaceID = windowState.spaceID else { return }
            Task {
                await tabOrganizerManager.organizeTabs(in: spaceID, using: tabs)
            }
        }
        .environmentObject(browserManager)
        .environmentObject(browserManager.gradientColorManager)
        .environmentObject(browserManager.splitManager)
        .environmentObject(hoverSidebarManager)
        .modifier(FullScreenButtons(windowState: windowState))
        .preferredColorScheme(resolvedColorScheme)
        .environment(\.nookUsesDefaultSpaceTheme, spaceTheme == nil)
        .environment(\.vegaSpaceAccent, windowAccent)
        .environment(\.vegaGround, sidebarGround)
    }

    /// Accent of the space this window shows; nil for private windows, which keep their own look.
    private var spaceAccentHex: String? {
        guard !windowState.isIncognito, let spaceID = windowState.spaceID else { return nil }
        return tabs.space(spaceID)?.accentHex
    }

    /// The space's Edit Theme Color theme. Private windows and the Agent space never take one.
    private var spaceTheme: SpaceTheme? {
        guard !windowState.isIncognito else { return nil }
        if let draft = windowState.spaceDraftTheme { return draft }
        guard !showsAgentSpace, let spaceID = windowState.spaceID else { return nil }
        return tabs.space(spaceID)?.theme
    }

    /// While a swipe runs, the space it brings in and how far in it is, 0 to 1.
    private var swipedSpace: (id: UUID, share: Double)? {
        guard !windowState.isIncognito, let swipe = windowState.spaceSwipe, swipe.from != swipe.to else { return nil }
        if swipe.from == windowState.spaceID { return (swipe.to, swipe.progress) }
        if swipe.to == windowState.spaceID { return (swipe.from, 1 - swipe.progress) }
        return nil
    }

    private func applyAccent(_ hex: String?) {
        guard let hex, windowRegistry.activeWindowId == windowState.id else { return }
        browserManager.gradientColorManager.setImmediate(SpaceGradient.accent(hex: hex))
    }

    /// The window in front lends its colour to the rest of Vega.
    private func shareAccent() {
        guard windowRegistry.activeWindowId == windowState.id else { return }
        VegaTheme.shared.accent = windowAccent
    }

    private var chromeSpace: SpaceRecord? {
        guard !windowState.isIncognito, !showsAgentSpace else { return nil }
        return windowState.spaceID.flatMap { tabs.space($0) }
    }

    /// The colour the sidebar is painted from. A private window has its own neutral one.
    private var windowAccent: Color {
        chromeSpace?.chromeColour ?? (windowState.isIncognito ? NookDesign.Surface.incognitoAccent : VegaTheme.shared.accent)
    }

    /// The sidebar's colour, which what floats over the window takes too. Liquid Glass has none.
    private var sidebarGround: Color? {
        let mode = spaceTheme?.mode
        let dark = mode == .dark || (mode != .light && colorScheme == .dark)
        guard !nookSettings.chromeGlass else { return nil }
        return chromeSpace?.sidebarGround(
            dark: dark, strength: dark ? nookSettings.sidebarStrengthDark : nookSettings.sidebarStrengthLight)
    }

    private var resolvedColorScheme: ColorScheme? {
        switch nookSettings.appearanceMode {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil  // Follow system appearance
        }
    }

    private var showsAgentSpace: Bool {
        windowState.spaceID != nil && windowState.spaceID == tabs.agentSpaceID
    }

    // MARK: - Layout Components

    @ViewBuilder
    private func WindowBackground() -> some View {
        // Private windows keep the neutral incognito accent, never the space's color.
        let accent = windowState.isIncognito
            ? SpaceGradient.incognito.primaryColor
            : spaceAccentHex.map { SpaceGradient.accent(hex: $0).primaryColor } ?? SpaceGradient.default.primaryColor
        let isActive = windowRegistry.activeWindowId == windowState.id

        // One space's colour fades in over the last one's, and during a swipe the next one's follows the fingers.
        ZStack {
            SpaceChromeBackground(theme: spaceTheme, accent: accent, isActive: isActive,
                                  vivid: !windowState.isIncognito && !showsAgentSpace)
                .spaceThemeAppearance(spaceTheme)
                .id(windowState.spaceID)
                // The old colour stays whole underneath until the new one covers it, so nothing shows through.
                .transition(.asymmetric(
                    insertion: .opacity,
                    removal: .opacity.animation(.linear(duration: 0.01).delay(NookDesign.Motion.spaceBlendDuration))))
            if let swiped = swipedSpace, let space = tabs.space(swiped.id) {
                SpaceChromeBackground(theme: space.theme, accent: space.accentColor, isActive: isActive, vivid: !space.isAgent)
                    .spaceThemeAppearance(space.theme)
                    .opacity(swiped.share)
                    .transition(.opacity)
            }
        }
            .animation(NookDesign.Motion.spaceBlend, value: windowState.spaceID)
            .animation(NookDesign.Motion.standard, value: windowState.spaceDraftTheme == nil)
            // Private windows tint all chrome so they are never mistaken for a regular window.
            .overlay(windowState.isIncognito ? NookDesign.Surface.privateTint : Color.clear)
            // So is the Agent space, with its fixed gradient.
            .overlay(Rectangle().fill(NookDesign.Surface.agentGradient).opacity(showsAgentSpace && windowState.spaceDraftTheme == nil ? NookDesign.Surface.agentChromeOpacity : 0))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .backgroundDraggable()
            .environment(windowState)
            .animation(NookDesign.Motion.standard, value: isActive)
    }

    @ViewBuilder
    private func SidebarWebViewStack() -> some View {
        // FORK: the chat is always on the right: docked as a sidebar there, or floating over the page.
        // It never takes the tab sidebar's side.
        let aiDocked = windowState.isSidebarAIChatVisible && !nookSettings.aiChatFloating
        let sidebarVisible = windowState.isSidebarVisible
        let sidebarOnRight = nookSettings.sidebarPosition == .right
        let sidebarOnLeft = nookSettings.sidebarPosition == .left
        let bordered = !nookSettings.hideWebContentBorder

        HStack(spacing: 0) {
            if sidebarOnLeft {
                SpacesSidebar()
                    .zIndex(10)
            }
            WebContent()
                .overlay(alignment: .bottomTrailing) {
                    if windowState.isSidebarAIChatVisible && nookSettings.aiChatFloating {
                        FloatingAIChat()
                    }
                }
            if aiDocked {
                AISidebar()
            }
            if !sidebarOnLeft {
                SpacesSidebar()
                    .zIndex(10)
            }
        }
        // The page's colour is sampled again once the chat has opened, closed, moved or stopped being dragged, so
        // the strip that shows while the page catches up is the page's colour and not white.
        .task(id: "\(windowState.isSidebarAIChatVisible)-\(nookSettings.aiChatFloating)-\(Int(windowState.aiSidebarWidth))") {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            browserManager.tabs.selectedSession(in: windowState)?.resampleBackgroundColor()
        }
        // No page inset on a side that a sidebar or the docked chat already covers.
        .padding(.trailing, !bordered || (sidebarVisible && sidebarOnRight) || aiDocked ? 0 : NookDesign.Chrome.pageInset)
        .padding(.leading, !bordered || (sidebarVisible && sidebarOnLeft) ? 0 : NookDesign.Chrome.pageInset)
    }

    /// The chat as a card over the page's bottom-right corner. Drag its top edge to move it.
    @ViewBuilder
    private func FloatingAIChat() -> some View {
        let shape = NookDesign.Radius.shape(NookDesign.Tab.panelRadius)
        VStack(spacing: 0) {
            DevPanelColumn()
        }
        // As tall as 560 pt, less when the window is shorter.
        .frame(width: min(max(windowState.aiSidebarWidth, 320), 440))
        .frame(maxHeight: 560)
        .vegaOnPanel()
        .background(.vegaPanel, in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
        // The header is the handle: a drag that starts in the top 56 pt moves the card. Buttons and text below keep working.
        .simultaneousGesture(DragGesture(coordinateSpace: .global)
            .onChanged { value in
                if floatingChatDragging == nil { floatingChatDragging = value.startLocation.y - floatingChatTop < 56 }
                guard floatingChatDragging == true else { return }
                floatingChatOffset = CGSize(width: floatingChatBase.width + value.translation.width,
                                            height: floatingChatBase.height + value.translation.height)
            }
            .onEnded { _ in
                if floatingChatDragging == true { floatingChatBase = floatingChatOffset }
                floatingChatDragging = nil
            })
        .background(GeometryReader { proxy in
            Color.clear.onChange(of: proxy.frame(in: .global).minY, initial: true) { _, y in floatingChatTop = y }
        })
        .padding(16)
        .offset(floatingChatOffset)
        .transition(.scale(scale: 0.94, anchor: .bottomTrailing).combined(with: .opacity))
        .environmentObject(browserManager)
        .environment(windowState)
        .environment(nookSettings)
        .zIndex(2500)
    }

    @ViewBuilder
    private func SpacesSidebar() -> some View {
        if windowState.isSidebarVisible {
            SpacesSideBarView()
                .environment(\.nookBaseColorScheme, systemColorScheme)
                .spaceThemeAppearance(spaceTheme)
                // Becomes its column in the library as the library comes out, as in Arc.
                .modifier(LibraryFade())
                .scrollIndicators(windowState.isSidebarResizeHovered ? .hidden : .automatic)
                .frame(width: windowState.shownSidebarWidth(nookSettings))
                .overlay(alignment: nookSettings.sidebarPosition == .left ? .trailing : .leading) {
                    // The expanded address panel extends across this edge. Suspend the
                    // native resize target so it cannot paint or steal clicks over the panel.
                    if !windowState.isAddressEditing {
                        SidebarResizeView()
                            .frame(maxHeight: .infinity)
                            .environmentObject(browserManager)
                            .environment(windowState)
                    }
                }
                .environmentObject(browserManager)
                .environment(windowState)
                .environment(commandPalette)
                .environmentObject(browserManager.gradientColorManager)
        }
    }

    @ViewBuilder
    private func WebContent() -> some View {
        let cornerRadius = NookDesign.Radius.page
        let hasTopBar = nookSettings.topBarAddressView
        let bordered = !nookSettings.hideWebContentBorder

        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                if bordered {
                    WebsiteLoadingIndicator()
                        .zIndex(3000)
                }

                VStack(spacing: 0) {
                if hasTopBar {
                    TopBarView()
                        .environmentObject(browserManager)
                        .environment(windowState)
                        .zIndex(2500)
                }

                // Developer Mode on this site: Arc's address and tools bar over the page.
                if browserManager.showsDeveloperBar(in: windowState),
                   let session = browserManager.tabs.selectedSession(in: windowState) {
                    DeveloperBar(session: session)
                        .environmentObject(browserManager)
                        .environment(windowState)
                        .clipShape(UnevenRoundedRectangle(
                            topLeadingRadius: hasTopBar ? 0 : cornerRadius, bottomLeadingRadius: 0,
                            bottomTrailingRadius: 0, topTrailingRadius: hasTopBar ? 0 : cornerRadius, style: .continuous))
                        .zIndex(2400)
                }

                WebsiteView()
                    .zIndex(2000)
                    // FORK: an open note covers the page, as History does.
                    .overlay {
                        if let noteID = NoteStore.shared.openNote[windowState.id] {
                            NotePageView(noteID: noteID) { NoteStore.shared.openNote[windowState.id] = nil }
                                .id(noteID)
                                .transition(.opacity)
                        }
                    }
                    .onChange(of: windowState.selectedItemID) { _, _ in NoteStore.shared.openNote[windowState.id] = nil }
                    .overlay(alignment: .topTrailing) {
                        if windowState.isPortraitCaptureVisible,
                           let session = browserManager.tabs.selectedSession(in: windowState) {
                            PortraitCaptureView(session: session)
                                .environmentObject(browserManager)
                                .environment(windowState)
                                .padding(NookDesign.Spacing.md)
                                .transition(.scale(scale: 0.92, anchor: .topTrailing).combined(with: .opacity))
                                .zIndex(2600)
                        }
                    }
                }
                // The loading indicator sits in the window's top inset, outside the frame
                // whose edges cast the shadow.
                .nookWebPageShadow(in: NookDesign.Radius.shape(cornerRadius), enabled: bordered)
            }

            // No inset to sit in, so it floats over the page's top edge.
            if !bordered {
                WebsiteLoadingIndicator()
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            if aiService.isExecutingTools {
                ToolExecutionGlowView()
                    .transition(.opacity.animation(.easeInOut(duration: 0.3)))
                    .allowsHitTesting(false)
            }
        }
        .padding(.bottom, bordered ? NookDesign.Chrome.pageInsetBottom : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func AISidebar() -> some View {
        DevPanelColumn()
            .frame(width: windowState.aiSidebarWidth)
            .overlay(alignment: .leading) {
                AISidebarResizeView()
                    .frame(maxHeight: .infinity)
                    .environmentObject(browserManager)
                    .environment(windowState)
            }
            .vegaOnPanel()
            .background(.vegaPanel, ignoresSafeAreaEdges: .vertical)
            .transition(.move(edge: .trailing).combined(with: .opacity))
            .environmentObject(browserManager)
            .environment(windowState)
            .environment(nookSettings)
    }

    private func websiteColumnClipShape(cornerRadius: CGFloat, hasTopBar: Bool) -> AnyShape {
        if hasTopBar {
            return AnyShape(UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: cornerRadius,
                bottomTrailingRadius: cornerRadius,
                topTrailingRadius: 0,
                style: .continuous
            ))
        } else {
            return AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }
}

struct TrafficLights: NSViewRepresentable, Animatable {
    let visible: Bool
    /// FORK: moves them with the floating sidebar, as Arc's ride inside its hover panel.
    var shift: CGSize = .zero
    /// Fades them with whatever they belong to at the moment (the sidebar, then the library).
    var alpha: CGFloat = 1

    /// So the library's spring fades them frame by frame instead of jumping at the end.
    var animatableData: CGFloat {
        get { alpha }
        set { alpha = newValue }
    }

    func makeNSView(context: Context) -> TrafficLightsView { TrafficLightsView() }
    func updateNSView(_ view: TrafficLightsView, context: Context) {
        view.visible = visible
        view.alpha = alpha
        view.shift = shift
    }
}

/// The only code that shows or hides the window buttons. Leaving full screen paints a frame with
/// them at the bare inset before the toolbar is back, so they stay hidden until the exit ends.
final class TrafficLightsView: NSView {
    var visible = true {
        didSet { if visible != oldValue { apply() } }
    }
    var alpha: CGFloat = 1 {
        didSet {
            guard alpha != oldValue else { return }
            for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                window?.standardWindowButton(type)?.alphaValue = alpha
            }
        }
    }
    var shift: CGSize = .zero {
        didSet { if shift != oldValue { place() } }
    }
    private var exitingFullScreen = false
    private var observers: [any NSObjectProtocol] = []

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        guard let window else { return }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: NSWindow.didResizeNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.place() }
            },
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.place() }
            },
            // AppKit can move a button again right after its frame notice (macOS 27 does this to the green one), so
            // each window update checks all three once more.
            center.addObserver(forName: NSWindow.didUpdateNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.place() }
            },
            center.addObserver(forName: NSWindow.willExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setExiting(true) }
            },
            center.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setExiting(false) }
            },
        ]
        // AppKit puts the buttons back where it wants them on its own title bar layouts (a new window title, among
        // others), with none of the notices above. So each one reports when it moves; `place` leaves it alone once it
        // is where it belongs, which ends the round.
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            guard let button = window.standardWindowButton(type) else { continue }
            button.postsFrameChangedNotifications = true
            observers.append(center.addObserver(forName: NSView.frameDidChangeNotification, object: button, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.place() }
            })
        }
        apply()
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    private func setExiting(_ exiting: Bool) {
        exitingFullScreen = exiting
        apply()
    }

    private func apply() {
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window?.standardWindowButton(type)?.isHidden = !visible || exitingFullScreen
            window?.standardWindowButton(type)?.alphaValue = alpha
        }
        place()
    }

    /// FORK: Arc's window button position, 12 pt from the left with 23 pt between them (13 here reads back as x=12;
    /// the system puts them at 18 and 18), centred on the same line as the title row's buttons. Absolute targets, so
    /// a layout pass that moves them back is simply corrected again and there is no loop.
    private func place() {
        guard let window, !window.styleMask.contains(.fullScreen) else { return }
        let columns: [(NSWindow.ButtonType, CGFloat)] = [(.closeButton, 13), (.miniaturizeButton, 36), (.zoomButton, 59)]
        // The title row's centre line, measured from the window's top: the buttons' parent does not start exactly there.
        let line = window.frame.height - NookDesign.Spacing.sidebarTop / 2 - shift.height
        for (type, x) in columns {
            guard let button = window.standardWindowButton(type), let parent = button.superview else { continue }
            let centre = parent.convert(NSPoint(x: 0, y: line), from: nil).y
            let target = NSPoint(x: x + shift.width, y: centre - button.frame.height / 2)
            if button.frame.origin != target { button.setFrameOrigin(target) }
        }
    }
}
