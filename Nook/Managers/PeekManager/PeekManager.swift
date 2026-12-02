// Licensed under GPL-3.0. See LICENSE.
//
//  PeekManager.swift
//  Nook
//
//  Created by Jonathan Caudill on 24/09/2025.
//

import Foundation
import Observation
import NookWeb

/// The preview (Peek): a page shown in a card over a window, as a detached page that runs like a tab and
/// becomes one when moved to a tab or split. Every floating page is one: a link opened over a page, a link
/// from another app, a sign-in popup. A newer one covers the earlier one, which returns when it goes.
@MainActor
@Observable
final class PeekManager {
    private struct Entry {
        let page: PageSession
        let windowId: UUID
        /// The tab it opened over, and shows with. nil over a space with no tab open: it shows while none is.
        let tabID: UUID?
        let spaceID: UUID?
        /// The tab the preview was opened from; moving the page to a tab nests it there.
        var openerID: UUID?
        /// Runs once when the page leaves the preview, closed or moved to a tab (a sign-in flow waits on it).
        var closed: (() -> Void)?
    }

    /// Oldest first, outside the tab tree. A window shows the last of its own.
    private var entries: [Entry] = []

    @ObservationIgnored weak var browserManager: BrowserManager?

    func attach(browserManager: BrowserManager) {
        self.browserManager = browserManager
    }

    /// The page the preview shows over `windowId`.
    func page(in windowId: UUID) -> PageSession? { shownIndex(in: windowId).map { entries[$0].page } }

    private func shownIndex(in windowId: UUID) -> Int? {
        let window = browserManager?.windowRegistry?.windows[windowId]
        // A tab keeps its preview when it moves to another space; over no tab, the space is all there is to go by.
        return entries.lastIndex {
            $0.windowId == windowId && $0.tabID == window?.selectedItemID && ($0.tabID != nil || $0.spaceID == window?.spaceID)
        }
    }

    /// Previews of `windowId` whose tab has closed, or whose space has gone when it had no tab.
    func orphans(in windowId: UUID) -> [UUID] {
        guard let tabs = browserManager?.tabs else { return [] }
        return entries.filter { $0.windowId == windowId && ($0.tabID.map { tabs.item($0) == nil } ?? $0.spaceID.map { tabs.space($0) == nil } ?? false) }.map(\.page.itemID)
    }

    func dismissOrphans(in windowId: UUID) {
        let gone = orphans(in: windowId)
        entries.filter { gone.contains($0.page.itemID) }.forEach { dismiss($0.page) }
    }

    /// Whether `page` waits under a newer preview, or for its tab.
    func isCovered(_ page: PageSession) -> Bool {
        guard let entry = entries.first(where: { $0.page === page }) else { return false }
        return self.page(in: entry.windowId) !== page
    }

    func presentExternalURL(_ url: URL, from source: PageSession?) {
        // A private page never falls back to the default persistent store.
        guard let browserManager, let source, let profile = source.profile,
              let window = browserManager.tabs.window(for: source) else { return }
        let shown = page(in: window.id)

        // The same link again closes the preview; another one replaces what shows.
        dismissPeek(in: window.id)
        guard shown?.url != url else { return }
        show(browserManager.tabs.openDetached(url: url, profile: profile, in: window), in: window, openerID: source.itemID)
    }

    /// A link from another app, in the data store of the last regular window's space. A private window never takes it.
    func present(url: URL) {
        guard let browserManager, let window = browserManager.openBrowserWindow(),
              let profile = window.spaceID.flatMap({ browserManager.tabs.profile(forSpace: $0) }) ?? browserManager.currentProfile
        else { return }
        present(browserManager.tabs.openDetached(url: url, profile: profile, in: window))
    }

    /// A page made elsewhere (a link from another app, a sign-in popup), over its own window, else over a new
    /// one: private for a private page. False when no window can be opened.
    @discardableResult
    func present(_ page: PageSession, closed: (() -> Void)? = nil) -> Bool {
        guard let browserManager else { return false }
        let own = page.detachedWindow.flatMap { browserManager.windowRegistry?.windows[$0.id] }
        guard let window = own ?? (page.isPrivate ? browserManager.createIncognitoWindow() : browserManager.openBrowserWindow())
        else { return false }
        page.detachedWindow = window
        show(page, in: window, closed: closed)
        browserManager.activateBrowserWindow(window)
        return true
    }

    private func show(_ page: PageSession, in window: BrowserWindowState, openerID: UUID? = nil, closed: (() -> Void)? = nil) {
        page.onClose = { [weak self, weak page] in
            if let page { self?.dismiss(page) }
        }
        entries.append(Entry(page: page, windowId: window.id, tabID: window.selectedItemID, spaceID: window.spaceID, openerID: openerID, closed: closed))
    }

    /// Ends one preview page, shown or covered.
    func dismiss(_ page: PageSession) {
        guard let index = entries.firstIndex(where: { $0.page === page }) else { return }
        let entry = entries.remove(at: index)
        browserManager?.tabs.endDetached(page)
        entry.closed?()
    }

    /// Closes what the window's preview shows.
    func dismissPeek(in windowId: UUID) {
        if let page = page(in: windowId) { dismiss(page) }
    }

    /// The window is going: every preview over it goes with it.
    func dismissAll(in windowId: UUID) {
        entries.filter { $0.windowId == windowId }.forEach { dismiss($0.page) }
    }

    /// Takes the shown page out of the preview, to become a tab.
    private func take(from windowId: UUID) -> Entry? {
        guard let index = shownIndex(in: windowId) else { return nil }
        let entry = entries.remove(at: index)
        entry.closed?()
        return entry
    }

    func moveToSplitView(in windowId: UUID) {
        guard let browserManager, let window = browserManager.windowRegistry?.windows[windowId],
              let entry = take(from: windowId) else { return }
        let previous = window.selectedItemID
        guard let itemID = browserManager.tabs.adopt(entry.page, in: window, from: entry.openerID) else { return }
        // The adopted page is selected; pair it with the page the window showed before.
        if let previous, previous != itemID {
            browserManager.tabs.select(previous, in: window)
            browserManager.splitManager.enterSplit(with: itemID, placeOn: .right, in: window)
        }
    }

    /// Moves the page to a tab, in the window's space or in `spaceID` (the window switches to that space).
    func moveToNewTab(in windowId: UUID, space spaceID: UUID? = nil) {
        guard let browserManager, let window = browserManager.windowRegistry?.windows[windowId],
              let entry = take(from: windowId) else { return }
        let elsewhere = spaceID != nil && spaceID != window.spaceID
        if let spaceID, elsewhere { browserManager.tabs.setSpace(spaceID, in: window) }
        // It nests under the tab it came from only when it stays in that tab's space.
        browserManager.tabs.adopt(entry.page, in: window, from: elsewhere ? nil : entry.openerID)
    }

    func canEnterSplitView(in windowId: UUID) -> Bool {
        browserManager.map { !$0.splitManager.isSplit(for: windowId) } ?? false
    }
}
