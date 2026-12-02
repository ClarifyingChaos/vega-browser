// Licensed under GPL-3.0. See LICENSE.
//
//  BrowserManager+Arc.swift
//  Nook
//
//  FORK: actions behind the Arc menu items the fork adds (File, View, Tabs, Spaces, Archive,
//  Window). Each works on the active window and reuses the existing tab, split and window code.
//

import AppKit
import PDFKit
import SwiftUI
import NookDesign
import Observation
import NookTabsCore
import NookWeb
import UniformTypeIdentifiers

/// Dia's Show Full URL: the address bar shows scheme, host and path in full. Kept in UserDefaults
/// under the fork's own key, so the shared settings service stays untouched.
@MainActor @Observable
final class FullURLDisplay {
    static let shared = FullURLDisplay()
    private static let key = "fork.showFullURL"
    var isOn: Bool = UserDefaults.standard.bool(forKey: key) {
        didSet { UserDefaults.standard.set(isOn, forKey: Self.key) }
    }
}

/// Window numbers the person set to Stay on Top.
@MainActor @Observable
final class FloatingWindows {
    static let shared = FloatingWindows()
    var numbers: Set<Int> = []
}

extension BrowserManager {
    private var activeWindowState: BrowserWindowState? { windowRegistry?.activeWindow }

    // MARK: - Tabs

    /// Asks for a name, then makes the folder at the top of the space's tabs.
    func newFolder(in spaceID: UUID) {
        dialogManager.showDialog(NewFolderDialog(onCreate: { [weak self] name in
            _ = self?.tabs.createFolder(title: name, in: .tabs(spaceID: spaceID), after: nil)
            self?.dialogManager.closeDialog()
        }, onCancel: { [weak self] in self?.dialogManager.closeDialog() }))
    }

    private static let clearTodayUnaskedKey = "fork.clearToday.unasked"

    /// Arc's Clear Today: archive the current space's unpinned tabs, all of them or the ones chosen.
    func clearToday() {
        guard let window = activeWindowState, let spaceID = window.spaceID else { return }
        let items = tabs.children(of: .tabs(spaceID: spaceID))
        let ids = items.map(\.id), hasFolders = items.contains(where: \.isFolder)
        guard !ids.isEmpty else { return }
        if UserDefaults.standard.bool(forKey: Self.clearTodayUnaskedKey) { return tabs.close(ids, archive: true) }
        dialogManager.showDialog(ClearTabsDialog(choices: ClearTabsDialog.choices(ids: ids, selected: window.selectedItemID, hasFolders: hasFolders), hasFolders: hasFolders, onClose: { [weak self] ids, dontAsk in
            if dontAsk { UserDefaults.standard.set(true, forKey: Self.clearTodayUnaskedKey) }
            self?.tabs.close(ids, archive: true)
            self?.dialogManager.closeDialog()
        }, onCancel: { [weak self] in self?.dialogManager.closeDialog() }))
    }

    /// Arc's Reset All Tabs in This Space: every pinned tab and favorite goes back to its pinned URL.
    func resetAllTabsInSpace() {
        guard let spaceID = activeWindowState?.spaceID else { return }
        func reset(_ parent: Parent) {
            for item in tabs.children(of: parent) {
                switch item.kind {
                case .folder: reset(.folder(itemID: item.id))
                case .tab: if tabs.hasLeftHome(item.id) { tabs.resetToHome(item.id) }
                }
            }
        }
        reset(.favorites(spaceID: spaceID))
        reset(.pinned(spaceID: spaceID))
    }

    /// Shows the sidebar and opens every folder above the selected tab.
    func revealSelectedTabInSidebar() {
        guard let window = activeWindowState, let selected = window.selectedItemID else { return }
        if !window.isSidebarVisible { toggleSidebar(for: window) }
        var parent = tabs.item(selected)?.parent
        while case .folder(let folderID)? = parent {
            tabs.openFolder(folderID)
            parent = tabs.item(folderID)?.parent
        }
        if case .pinned(let spaceID)? = parent { tabs.setPinnedCollapsed(false, space: spaceID) }
    }

    /// Folds or unfolds the current space's pinned section, as Arc's Expand/Collapse Pinned Tabs.
    func togglePinnedSection() {
        guard let spaceID = activeWindowState?.spaceID else { return }
        tabs.setPinnedCollapsed(!tabs.isPinnedCollapsed(space: spaceID), space: spaceID)
    }

    var isPinnedSectionCollapsed: Bool {
        activeWindowState?.spaceID.map { tabs.isPinnedCollapsed(space: $0) } ?? false
    }

    // MARK: - Profiles

    /// Arc's Change Profile: the active space moves to another profile's logins, or a new empty one.
    /// A profile no space uses any more is wiped, so the last space leaving one asks first.
    func changeProfile(to target: ProfileSummary?) {
        guard let window = activeWindowState, let spaceID = window.spaceID, !window.isIncognito,
              let current = tabs.profiles.first(where: { $0.spaceIDs.contains(spaceID) }), target?.id != current.id else { return }
        let move = { [tabs] in
            tabs.setProfile(spaceID, to: target?.id, name: target == nil ? "Profile \(tabs.profiles.count + 1)" : nil)
        }
        guard current.spaceIDs == [spaceID] else { move(); return }
        let alert = SystemAlert.make("Leave “\(current.name)”?",
                                     "No other space uses this profile, so its logins, cookies and history will be deleted. You can't undo this.",
                                     style: .warning, buttons: ["Change Profile", "Cancel"])
        alert.buttons.first?.hasDestructiveAction = true
        SystemAlert.present(alert) { response in
            if response == .alertFirstButtonReturn { move() }
        }
    }

    // MARK: - Split View

    /// Arc's Add Split View: opens the search engine's start page beside the current tab.
    func addSplitView() {
        guard let window = activeWindowState, window.selectedItemID != nil,
              let id = tabs.open(url: startPageURL, in: window, placement: .background) else { return }
        splitManager.enterSplit(with: id, placeOn: .right, in: window)
    }

    /// Closes the active pane's tab and leaves the other pane as the page.
    func closeActiveSplitPane() {
        guard let window = activeWindowState, let split = window.split else { return }
        let side = splitManager.activeSide(for: window.id) ?? .right
        let closing = side == .left ? split.leftItemID : split.rightItemID
        splitManager.exitSplit(keep: side == .left ? .right : .left, for: window.id)
        tabs.close(closing, archive: true)
    }

    // MARK: - Split focus and windows (from Dia)

    /// Moves focus to the other split pane by selecting its tab.
    func focusSplitPane() {
        guard let window = activeWindowState, let split = window.split else { return }
        let current = splitManager.activeSide(for: window.id) ?? .left
        // Two panes: next and previous both mean the other one.
        let target = current == .left ? split.rightItemID : split.leftItemID
        tabs.select(target, in: window)
    }

    /// Dia's Merge All Windows: every tab and pinned item of the other regular windows' spaces stays
    /// where it is (spaces are shared); the windows themselves close, leaving the active one.
    func mergeAllWindows() {
        guard let registry = windowRegistry, let keep = registry.activeWindow else { return }
        let others = registry.windows.values.filter { $0.id != keep.id && !$0.isIncognito }
        for window in others { window.window?.close() }
    }

    var canMergeWindows: Bool {
        guard let registry = windowRegistry, let keep = registry.activeWindow else { return false }
        return registry.windows.values.contains { $0.id != keep.id && !$0.isIncognito }
    }

    // MARK: - Windows

    /// Arc's Little Arc: the start page in a preview, outside the sidebar.
    func openLittleArcWindow() {
        peekManager.present(url: startPageURL)
    }

    /// Arc's Blank Window: a new window with the sidebar hidden, so the page has the whole frame.
    /// shortcut: assumes Arc's blank window is sidebar-less; verify against Arc and adjust.
    func openBlankWindow() {
        createNewWindow()?.isSidebarVisible = false
    }

    /// Arc's Stay On Top: the active window floats above other apps' windows.
    func toggleStayOnTop() {
        guard let window = activeWindowState?.window else { return }
        window.level = window.level == .floating ? .normal : .floating
        FloatingWindows.shared.numbers.formSymmetricDifference([window.windowNumber])
    }

    /// Reads the observable copy so the menu title updates; NSWindow.level is not observable.
    var isActiveWindowOnTop: Bool {
        guard let number = activeWindowState?.window?.windowNumber else { return false }
        return FloatingWindows.shared.numbers.contains(number)
    }

    // MARK: - Notes

    /// Arc's New Note: an empty note in the current space, opened for typing.
    func newNote() {
        guard let window = activeWindowState, let spaceID = window.spaceID, !window.isIncognito else { return }
        let note = NoteStore.shared.add(in: spaceID)
        NoteStore.shared.openNote[window.id] = note.id
    }

    // MARK: - Page

    /// Saves the page as a Safari web archive, the format WebKit writes and Safari opens.
    func savePageAs() {
        guard let page = tabs.activeWindowSession, let webView = page.webView, let window = activeWindowState?.window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.webArchive]
        panel.nameFieldStringValue = (page.title.isEmpty ? (page.url.host ?? "Page") : page.title)
            .replacingOccurrences(of: "/", with: "-")
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            webView.createWebArchiveData { result in
                // FORK: a failed save says so; before, a full disk or a protected folder was silent.
                let failure: Error?
                switch result {
                case .success(let data):
                    do { try data.write(to: url, options: .atomic); failure = nil } catch { failure = error }
                case .failure(let error):
                    failure = error
                }
                guard let failure else { return }
                Task { @MainActor in
                    SystemAlert.present(SystemAlert.make("Couldn't save the page", failure.localizedDescription, style: .warning, buttons: ["OK"])) { _ in }
                }
            }
        }
    }

    /// Arc's Capture Visible Area / Capture Full Page: a PNG of the page, copied, kept in the Library's Media view, and
    /// offered with a toast (View in Library, Save As…).
    func capturePage(fullPage: Bool) {
        guard let page = tabs.activeWindowSession, let windowID = activeWindowState?.id else { return }
        // The view on screen in this window; the tab's primary view may be another window's, or not displayed at all.
        guard let webView = getWebView(for: page.itemID, in: windowID) ?? page.webView else { return }
        let host = page.url.host ?? ""
        let fail: (String?) -> Void = { message in
            SystemAlert.present(SystemAlert.make("Couldn't capture the page", message ?? "The page has nothing to capture.", style: .warning, buttons: ["OK"])) { _ in }
        }
        // A capture is kept on disk, with the site's name in its file name, and on the clipboard: not from a private window.
        if page.isPrivate { return fail("Captures are not kept from private windows.") }
        pageImage(of: webView, fullPage: fullPage) { image, message in
            guard let image, let tiff = image.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return fail(message) }
            do { try CaptureLibrary.shared.save(png: png, image: image, host: host, fullPage: fullPage) } catch { fail(error.localizedDescription) }
        }
    }

    /// Capture: pick part of the page in front, then choose where its picture goes (CaptureOverlay).
    func startCapture() {
        guard let page = tabs.activeWindowSession, let windowID = activeWindowState?.id,
              let webView = getWebView(for: page.itemID, in: windowID) ?? page.webView else { return }
        // As capturePage: nothing of a private window is kept on disk or on the clipboard.
        guard !page.isPrivate else {
            SystemAlert.present(SystemAlert.make("Couldn't capture the page", "Captures are not kept from private windows.", style: .warning, buttons: ["OK"])) { _ in }
            return
        }
        CaptureSession.toggle(on: webView, host: page.url.host ?? "", accent: accentColor, browser: self)
    }

    /// The picture of a page's view: what is on screen, or the whole page.
    func pageImage(of webView: WKWebView, fullPage: Bool, finish: @escaping (NSImage?, String?) -> Void) {
        guard fullPage else {
            let config = WKSnapshotConfiguration()
            config.afterScreenUpdates = true
            // Twice the points: a Retina display's own pixels, so the picture is not soft.
            config.snapshotWidth = NSNumber(value: Double(webView.bounds.width * 2))
            webView.takeSnapshot(with: config) { image, error in finish(image, error?.localizedDescription) }
            return
        }
        // The whole scrollable page. A snapshot only sees what is on screen, so this asks WebKit for the page as a
        // PDF of the full rectangle and draws that; capped so a very long page cannot exhaust memory.
        webView.evaluateJavaScript("[document.documentElement.scrollWidth, document.documentElement.scrollHeight]") { result, _ in
            let size = (result as? [Double]) ?? []
            let width = max(1, size.first ?? Double(webView.bounds.width))
            let height = max(1, min(size.last ?? Double(webView.bounds.height), 16_000))
            let config = WKPDFConfiguration()
            config.rect = CGRect(x: 0, y: 0, width: width, height: height)
            webView.createPDF(configuration: config) { result in
                switch result {
                case .failure(let error): finish(nil, error.localizedDescription)
                case .success(let data):
                    guard let page = PDFDocument(data: data)?.page(at: 0) else { return finish(nil, nil) }
                    let box = page.bounds(for: .mediaBox)
                    let scale = min(2, 20_000 / max(box.height, 1), 4_000 / max(box.width, 1))
                    finish(page.thumbnail(of: CGSize(width: box.width * scale, height: box.height * scale), for: .mediaBox), nil)
                }
            }
        }
    }

    /// Asks where to put a captured picture and writes it there.
    func savePicture(_ png: Data, named name: String, over window: NSWindow) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = name
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            do { try png.write(to: url, options: .atomic) } catch {
                SystemAlert.present(SystemAlert.make("Couldn't save the capture", error.localizedDescription, style: .warning, buttons: ["OK"])) { _ in }
            }
        }
    }

    /// Save As… for the latest capture, or any capture file: a copy where the person picks.
    func saveCaptureAs(_ capture: Download) {
        guard let source = capture.destinationURL, let window = activeWindowState?.window else { return }
        let panel = NSSavePanel()
        // The Library's other media save as what they are.
        panel.allowedContentTypes = [UTType(filenameExtension: source.pathExtension) ?? .data]
        panel.nameFieldStringValue = source.lastPathComponent
        panel.beginSheetModal(for: window) { response in
            // Saving a capture over itself would delete it before the copy.
            guard response == .OK, let url = panel.url, url.standardizedFileURL != source.standardizedFileURL else { return }
            do {
                if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
                try FileManager.default.copyItem(at: source, to: url)
            } catch {
                SystemAlert.present(SystemAlert.make("Couldn't save the capture", error.localizedDescription, style: .warning, buttons: ["OK"])) { _ in }
            }
        }
    }

    /// Arc's Cast: a bar in the sidebar with the system AirPlay picker. It opens the device list
    /// on its own and goes away when the list closes (a device picked, or a click elsewhere).
    func castPage() {
        guard let window = activeWindowState else { return }
        if !window.isSidebarVisible { toggleSidebar(for: window) }
        withAnimation(NookDesign.Motion.standard) { window.isCastBarVisible = true }
    }

    /// Arc's Copy URL as Quote: the selected text as a Markdown quote, with the page's link.
    func copyURLAsQuote() {
        guard let page = tabs.activeWindowSession, let webView = page.webView else { return }
        let link = "[\(page.title.replacingOccurrences(of: "]", with: "\\]"))](\(page.url.absoluteString))"
        webView.evaluateJavaScript("window.getSelection().toString()") { result, _ in
            let selection = (result as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let quote = selection.isEmpty ? link
                : selection.split(separator: "\n", omittingEmptySubsequences: false).map { "> \($0)" }.joined(separator: "\n") + "\n\n" + link
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(quote, forType: .string)
        }
    }

    // MARK: - Archive

    /// Opens the Library on a tab: Archive, Spaces, Downloads or History.
    func openLibrary(_ tab: NookWeb.SidebarMenuTab) {
        guard let window = activeWindowState else { return }
        window.sidebarMenuSelectedTab = tab
        LibraryMotion.present(window)
    }

    /// Empties the Archive after a system confirmation; the tabs in it cannot come back.
    func confirmClearArchive() {
        let entries = tabs.archive.entries
        guard !entries.isEmpty else { return }
        let alert = SystemAlert.make("Clear the Archive?",
                                     "\(entries.count) archived \(entries.count == 1 ? "tab" : "tabs") will be deleted. You can't undo this.",
                                     style: .warning, buttons: ["Clear Archive", "Cancel"])
        alert.buttons.first?.hasDestructiveAction = true
        SystemAlert.present(alert) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else { return }
            for entry in entries { self.tabs.removeFromArchive(entry.id) }
        }
    }

    // MARK: - Helpers

    /// The search engine's home page, from the query template's scheme and host.
    private var startPageURL: URL {
        let template = nookSettings?.resolvedSearchEngineTemplate ?? "https://www.google.com/search?q=%@"
        var parts = URLComponents(string: template.replacingOccurrences(of: "%@", with: "")) ?? URLComponents()
        parts.path = "/"; parts.query = nil
        return parts.url ?? URL(string: "https://www.google.com/")!
    }
}
