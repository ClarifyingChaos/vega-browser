// Licensed under GPL-3.0. See LICENSE.
//
//  TabSwitcher.swift
//  Nook
//
//  Arc's Control-Tab: hold Control, press Tab to step through this window's recent tabs on a
//  card of page pictures, let go to switch; Shift goes back, Escape stays put.
//

import AppKit
import SwiftUI
import NookDesign
import NookTabsCore
import NookWeb
import NookUI

@MainActor
enum TabSwitcher {
    /// Watches for Control being let go (and Escape) while the card is open, and only then:
    /// a modifier release reaches no view, so nothing else can see it.
    private static var monitor: Any?
    private static var resignObserver: NSObjectProtocol?
    private static var closeObserver: NSObjectProtocol?
    private static var presentWork: DispatchWorkItem?
    private static let maxTabs = 8

    /// Control-Tab (`step` 1) or Control-Shift-Tab (-1): opens the card, or moves along it.
    static func step(_ step: Int, in window: BrowserWindowState, tabs: TabsController) {
        if var state = window.tabSwitcher {
            state.advance(by: step)
            window.tabSwitcher = state
            return
        }
        // A locked space shows none of its pages, not even as Control-Tab's pictures.
        guard !SpaceLock.shared.isLocked(window.spaceID),
              let state = TabSwitcherState.start(items: Array(tabs.recentItems(in: window).prefix(maxTabs)), step: step) else { return }
        // A quick tap can let Control go before this runs: then it is a plain flip to the last tab.
        guard NSEvent.modifierFlags.contains(.control) else {
            tabs.select(state.highlighted, in: window)
            return
        }
        window.tabSwitcher = state
        install(window: window, tabs: tabs)
        schedulePresent(window)
    }

    /// Shows the card once Control has been held `presentDelay`; a tap let go sooner never draws it.
    private static func schedulePresent(_ window: BrowserWindowState) {
        let started = ProcessInfo.processInfo.systemUptime
        let work = DispatchWorkItem { [weak window] in
            guard let window, var state = window.tabSwitcher,
                  TabSwitcherState.shouldPresent(elapsed: ProcessInfo.processInfo.systemUptime - started) else { return }
            state.isPresented = true
            withAnimation(NookDesign.Motion.quick) { window.tabSwitcher = state }
        }
        presentWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + TabSwitcherState.presentDelay, execute: work)
    }

    /// Switches to the highlighted tab, or to `itemID` when one was clicked.
    static func commit(_ window: BrowserWindowState, tabs: TabsController, to itemID: UUID? = nil) {
        guard let state = window.tabSwitcher else { return }
        finish(window)
        tabs.select(itemID ?? state.highlighted, in: window)
    }

    static func cancel(_ window: BrowserWindowState) { finish(window) }

    /// Closes a tab from its card; the card goes, and the strip with it when one tab is left.
    static func close(_ itemID: UUID, in window: BrowserWindowState, tabs: TabsController) {
        guard var state = window.tabSwitcher else { return }
        if state.remove(itemID) { window.tabSwitcher = state } else { finish(window) }
        tabs.close(itemID)
    }

    private static func finish(_ window: BrowserWindowState) {
        presentWork?.cancel()
        presentWork = nil
        window.tabSwitcher = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
    }

    private static func install(window: BrowserWindowState, tabs: TabsController) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        // A closing window takes the card with it (the key window is the one the keystroke came from).
        closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: NSApp.keyWindow, queue: .main) { [weak window] _ in
            MainActor.assumeIsolated { if let window { cancel(window) } }
        }
        // Control let go in another app is never seen here, so losing focus closes the card.
        resignObserver = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak window] _ in
            MainActor.assumeIsolated { if let window { cancel(window) } }
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak window] event in
            guard let window, window.tabSwitcher != nil else { return event }
            switch event.type {
            case .flagsChanged where !event.modifierFlags.contains(.control):
                commit(window, tabs: tabs)
            case .keyDown where event.keyCode == 53: // Escape
                cancel(window)
                return nil
            default:
                break
            }
            return event
        }
    }
}

/// One strip of cards in recent order, each a page's picture over a tab row. More than fit scroll sideways.
struct TabSwitcherOverlay: View {
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(TabsController.self) private var tabs

    private static let cardWidth: CGFloat = 152
    private static let gap = NookDesign.Spacing.xs

    var body: some View {
        if let state = windowState.tabSwitcher, state.isPresented {
            GeometryReader { box in
                let wanted = CGFloat(state.items.count) * (Self.cardWidth + Self.gap) - Self.gap
                let room = max(Self.cardWidth, box.size.width - 2 * (NookDesign.Spacing.xl + NookDesign.Spacing.md))
                VStack(spacing: NookDesign.Spacing.md) {
                    strip(state, scrolls: wanted > room)
                        .frame(width: min(wanted, room))
                    HStack(spacing: NookDesign.Spacing.xl) {
                        hint("\u{2303}Tab", "next")
                        hint("\u{21E7}\u{2303}Tab", "back")
                        hint("esc", "cancel")
                    }
                    .accessibilityHidden(true)
                }
                .padding(NookDesign.Spacing.md)
                .nookGlassSurface(in: NookDesign.Radius.shape(NookDesign.Tab.panelRadius))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
        }
    }

    private func strip(_ state: TabSwitcherState, scrolls: Bool) -> some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: Self.gap) {
                    ForEach(Array(state.items.enumerated()), id: \.element) { index, itemID in
                        if let item = tabs.item(itemID) {
                            TabSwitcherCard(item: item, session: tabs.session(for: item.id), selected: index == state.index) {
                                TabSwitcher.commit(windowState, tabs: tabs, to: item.id)
                            } close: {
                                TabSwitcher.close(item.id, in: windowState, tabs: tabs)
                            }
                            .frame(width: Self.cardWidth)
                            .id(itemID)
                        }
                    }
                }
            }
            .scrollIndicators(.never)
            .scrollDisabled(!scrolls)
            .mask {
                // The far end fades while there is more to scroll to.
                let fades = scrolls && state.index < state.items.count - 1
                LinearGradient(stops: [.init(color: .black, location: 0.9), .init(color: fades ? .clear : .black, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
            }
            .onAppear { reader.scrollTo(state.highlighted, anchor: .center) }
            .onChange(of: state.index) {
                withAnimation(NookDesign.Motion.fastSpatial) { reader.scrollTo(state.highlighted, anchor: .center) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func hint(_ keys: String, _ what: String) -> some View {
        HStack(spacing: NookDesign.Spacing.xs) {
            Text(keys).font(NookDesign.Font.captionStrong).foregroundStyle(.primary.opacity(0.8))
            Text(what).font(NookDesign.Font.caption).foregroundStyle(.secondary)
        }
    }
}

/// A card of 14 holding a picture of 10 and a row of 36. The icon and the title start 10 in, as in the sidebar.
private struct TabSwitcherCard: View {
    let item: Item
    let session: PageSession?
    let selected: Bool
    let choose: () -> Void
    let close: () -> Void

    @Environment(TabsController.self) private var tabs
    @State private var hovering = false

    private var unloaded: Bool { session?.isUnloaded ?? true }

    var body: some View {
        VStack(spacing: NookDesign.Spacing.xs) {
            picture
                .frame(height: 96)
                .frame(maxWidth: .infinity)
                .clipShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
                .opacity(unloaded ? 0.6 : 1)
                .overlay(alignment: .topTrailing) {
                    if hovering || selected {
                        Button(action: close) { NookSymbol("xmark", size: 10) }
                            .buttonStyle(NookIconButtonStyle(size: NookDesign.Size.rowButton, radius: NookDesign.Radius.sm))
                            .background(NookDesign.Radius.shape(NookDesign.Radius.sm).fill(.vegaPanel))
                            .padding(NookDesign.Spacing.xs)
                            .accessibilityLabel("Close Tab")
                    }
                }
            HStack(spacing: NookDesign.Spacing.md) {
                ItemFavicon(item: item, session: session)
                    .frame(width: 20, height: 20)
                Text(tabs.title(for: item))
                    .font(NookDesign.Font.body)
                    .foregroundStyle(unloaded ? .secondary : .primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let session, session.hasPlayingAudio {
                    NookSymbol(session.isAudioMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", size: 14).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
        }
        .padding(NookDesign.Spacing.xs)
        .background {
            let shape = NookDesign.Radius.shape(NookDesign.Tab.folderRadius)
            if selected { shape.fill(NookDesign.Surface.selection) } else { shape.fill(Color.primary.opacity(hovering ? 0.08 : 0)) }
        }
        .contentShape(NookDesign.Radius.shape(NookDesign.Tab.folderRadius))
        .onTapGesture(perform: choose)
        .onHover { hovering = $0 }
        .animation(NookDesign.Motion.fastEffects, value: hovering)
        .animation(NookDesign.Motion.fastSpatial, value: selected)
        .accessibilityElement(children: .combine)
        .accessibilityAction(.default, choose)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var picture: some View {
        if let image = session?.switcherSnapshot {
            // The frame decides the size; a filled picture on its own would push the card wide.
            Color.clear.overlay { Image(platformImage: image).resizable().aspectRatio(contentMode: .fill) }
        } else {
            NookDesign.Surface.field.overlay {
                if session?.isLoading == true {
                    ProgressView().controlSize(.regular)
                } else {
                    // A tab with no picture yet (never left while on screen) shows its icon large.
                    ItemFavicon(item: item, session: session).frame(width: 40, height: 40)
                }
            }
        }
    }
}
