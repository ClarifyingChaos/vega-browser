// Licensed under GPL-3.0. See LICENSE.
//
//  ExtensionLibraryOverlay.swift
//  Nook
//
//  Created by Bain Gurley on 21/09/2026.
//

import SwiftUI
import NookDesign
import NookSettings
import NookUI
import NookWeb

/// Where the URL bar's overflow button sits, reported so Site Controls can open from it.
struct ExtensionLibraryAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>?
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

/// Where the blocked pop-up indicator sits, reported so its notice can open from it.
struct PopupFlagAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>?
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

/// A system popover hung from a button elsewhere in the window, on the space's colour as every popover beside the
/// sidebar is. A window of its own, so a click in it never reaches what is under it.
private struct AnchoredPopover<Content: View>: View {
    let anchor: Anchor<CGRect>?
    @Binding var isPresented: Bool
    @ViewBuilder let content: () -> Content

    @Environment(BrowserWindowState.self) private var windowState
    @Environment(TabsController.self) private var tabs
    @Environment(\.nookSettings) private var settings

    var body: some View {
        GeometryReader { proxy in
            // With no button on screen (the sidebar hidden), it opens from the window's top corner.
            let frame = anchor.map { proxy[$0] } ?? CGRect(x: 76, y: 22, width: 1, height: 1)
            Color.clear
                .frame(width: frame.width, height: frame.height)
                .allowsHitTesting(false)
                .popover(isPresented: $isPresented, arrowEdge: edge) {
                    content()
                        .spacePopover(windowState.spaceID.flatMap { tabs.space($0) }?.accentColor)
                }
                .position(x: frame.midX, y: frame.midY)
        }
        .ignoresSafeArea()
    }

    private var edge: Edge {
        if anchor == nil || settings.topBarAddressView { return .bottom }
        return settings.sidebarPosition == .right ? .leading : .trailing
    }
}

/// Site Controls and its overflow menu.
struct ExtensionLibraryOverlay: View {
    let anchor: Anchor<CGRect>?
    /// A hidden sidebar held open by the pointer stays while its panel is up.
    let hover: HoverSidebarManager

    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @State private var isShowingMoreMenu = false

    var body: some View {
        if let settings = browserManager.nookSettings {
            AnchoredPopover(anchor: anchor, isPresented: Binding(
                get: { windowState.isExtensionLibraryVisible },
                set: { windowState.isExtensionLibraryVisible = $0 })) {
                HStack(alignment: .top, spacing: 0) {
                    ExtensionLibraryView(
                        browserManager: browserManager,
                        windowState: windowState,
                        settings: settings,
                        onDismiss: { close() },
                        onShowMoreMenu: { isShowingMoreMenu.toggle() }
                    )
                    if isShowingMoreMenu {
                        MoreMenuView(
                            browserManager: browserManager,
                            windowState: windowState,
                            onDismiss: { isShowingMoreMenu = false }
                        )
                        .padding([.vertical, .trailing], NookDesign.Spacing.lg)
                    }
                }
                .onDisappear { isShowingMoreMenu = false }
            }
            .onChange(of: windowState.isExtensionLibraryVisible) { _, open in hover.setSiteSettingsOpen(open, in: windowState.id) }
            .onChange(of: windowState.selectedItemID) { _, _ in close() }
            // The Library covers the button this hangs from.
            .onChange(of: windowState.isSidebarMenuVisible) { _, open in if open { close() } }
        }
    }

    private func close() {
        isShowingMoreMenu = false
        windowState.isExtensionLibraryVisible = false
    }
}

/// Says a click's window was blocked, the moment it is, from the indicator. Clicking elsewhere leaves it blocked.
struct PopupNoticeOverlay: View {
    let anchor: Anchor<CGRect>?
    let hover: HoverSidebarManager

    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(WindowRegistry.self) private var windowRegistry

    private var session: PageSession? { browserManager.tabs.selectedSession(in: windowState) }

    private var shows: Bool {
        session?.showsPopupNotice == true && !windowState.isExtensionLibraryVisible
            && windowRegistry.activeWindowId == windowState.id
    }

    var body: some View {
        AnchoredPopover(anchor: anchor, isPresented: Binding(get: { shows }, set: { if !$0 { session?.showsPopupNotice = false } })) {
            if let session, let blocked = session.blockedPopup {
                VStack(spacing: NookDesign.Spacing.lg) {
                    VStack(spacing: NookDesign.Spacing.xxs) {
                        Text("Pop-up blocked").font(NookDesign.Font.label)
                        Text(blocked.host ?? blocked.absoluteString)
                            .font(NookDesign.Font.secondary)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(blocked.absoluteString)
                    }
                    PopupChoiceButtons(session: session)
                }
                .padding(NookDesign.Spacing.lg)
                .frame(width: 244)
            }
        }
        .onChange(of: shows) { _, open in if open { hover.setSiteSettingsOpen(true, in: windowState.id) } else if !windowState.isExtensionLibraryVisible { hover.setSiteSettingsOpen(false, in: windowState.id) } }
    }
}

/// Open this one, or allow this site's from now on. Neither takes Return: a key already on its way opens nothing.
struct PopupChoiceButtons: View {
    let session: PageSession
    var done: () -> Void = {}

    var body: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            button("Open", prominent: true) { session.openBlockedPopup() }
            button("Always allow", prominent: false) {
                guard let host = session.url.host else { return }
                // Opened first: allowing the site forgets the blocked address.
                session.openBlockedPopup()
                SitePreferences.shared.update(host) { $0.allowsPopups = true }
                session.popupChoiceChanged()
            }
        }
    }

    private func button(_ title: String, prominent: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            session.showsPopupNotice = false
            done()
        } label: {
            Text(title)
                .font(NookDesign.Font.label)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(prominent ? Color.accentColor : Color.white.opacity(0.14), in: NookDesign.Radius.shape(NookDesign.Radius.md))
                .contentShape(NookDesign.Radius.shape(NookDesign.Radius.md))
        }
        .buttonStyle(.plain)
    }
}
