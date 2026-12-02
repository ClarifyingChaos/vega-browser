// Licensed under GPL-3.0. See LICENSE.
//
//  VegaUpdateDriver.swift
//  Nook
//
//  FORK: what Sparkle shows the person. It runs the update; this draws it, in Vega's own dialog (`VegaUpdateDialog`), and
//  sends back what was chosen. Nothing about the person or the Mac is sent: the permission it answers has no system profile.
//

import AppKit
import Sparkle
import SwiftUI

@MainActor
final class VegaUpdateDriver: NSObject, SPUUserDriver {
    weak var updater: SPUUpdater? { didSet { model.automatic = updater?.automaticallyDownloadsUpdates ?? true } }
    let model = VegaUpdateModel()
    private var panel: UpdatePanel?
    private var hosting: NSHostingView<VegaUpdateDialog>?
    /// What the shown screen answers to, set as each step starts.
    private var cancellation: (() -> Void)?
    private var acknowledgement: (() -> Void)?
    private var reply: ((SPUUserUpdateChoice) -> Void)?
    private var retryQuit: (() -> Void)?
    /// Try Again: the new check starts once Sparkle has finished with the failed one.
    private var retrying = false
    /// Where the panel's middle is: set in the window's middle, then by the person dragging it. Every screen is sized around it.
    private var center: CGPoint?
    private var lastSize = CGSize.zero
    private var mover: NSObjectProtocol?
    private var resizer: NSObjectProtocol?
    /// The middle of the Vega window the person is in, else of the screen: where the panel's middle goes.
    private var anchor: CGPoint {
        let host = NSApp.keyWindow.flatMap { $0 is NSPanel ? nil : $0 } ?? NSApp.mainWindow
            ?? NSApp.windows.first(where: { $0.isVisible && !($0 is NSPanel) })
        guard let frame = host?.frame ?? NSScreen.main?.visibleFrame else { return .zero }
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    override init() {
        super.init()
        model.onAutomatic = { [weak self] on in
            // Only what it says: off still checks, and showing the setting as it is writes nothing.
            guard let updater = self?.updater, updater.automaticallyDownloadsUpdates != on else { return }
            if on { updater.automaticallyChecksForUpdates = true }
            updater.automaticallyDownloadsUpdates = on
        }
        model.onChoose = { [weak self] choice in
            guard let self, let reply = self.reply else { return }
            self.reply = nil
            switch choice {
            case .install: reply(.install)
            case .remind: reply(.dismiss); self.hide()
            case .skip: reply(.skip); self.hide()
            }
        }
        model.onCancel = { [weak self] in self?.cancel() }
        model.onRestart = { [weak self] in self?.answerReady(.install) }
        model.onLater = { [weak self] in self?.answerReady(.dismiss); self?.hide() }
        model.onClose = { [weak self] in self?.acknowledge() }
        model.onRetry = { [weak self] in self?.retrying = true; self?.acknowledge() }
    }

    // MARK: - Showing

    private func show(_ screen: VegaUpdateModel.Screen, focus: Bool = true) {
        model.screen = screen
        if panel == nil {
            let hosting = NSHostingView(rootView: VegaUpdateDialog(model: model))
            hosting.sizingOptions = [.intrinsicContentSize]
            let panel = UpdatePanel(contentRect: CGRect(origin: .zero, size: hosting.fittingSize))
            panel.contentView = hosting
            panel.escape = { [weak self] in self?.model.escape() }
            self.hosting = hosting
            self.panel = panel
            // The window resizes itself with its top edge fixed when a screen changes; it is put back around the middle.
            // A move with no change of size is the person dragging it: the middle follows.
            mover = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.settle() }
            }
            resizer = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: panel, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.settle() }
            }
            if focus { NSApp.activate() }
            panel.makeKeyAndOrderFront(nil)
        }
        fit()
    }

    /// The panel takes the size of the screen it shows, around its middle.
    private func fit() {
        DispatchQueue.main.async { [self] in
            guard let panel, let hosting else { return }
            let size = hosting.fittingSize
            let middle = center ?? anchor
            center = middle
            lastSize = size
            panel.setFrame(CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height), display: true)
        }
    }

    private func settle() {
        guard let panel else { return }
        let size = panel.frame.size
        if size == lastSize {
            center = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
        } else if let center {
            lastSize = size
            panel.setFrame(CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height), display: true)
        }
    }

    private func hide() {
        center = nil
        [mover, resizer].compactMap { $0 }.forEach(NotificationCenter.default.removeObserver)
        mover = nil
        resizer = nil
        panel?.orderOut(nil)
        panel = nil
        hosting = nil
        cancellation = nil
        acknowledgement = nil
        retryQuit = nil
    }

    private func cancel() {
        let stop = cancellation
        cancellation = nil
        stop?()
        hide()
    }

    private func acknowledge() {
        let done = acknowledgement
        acknowledgement = nil
        hide()
        done?()
    }

    private func answerReady(_ choice: SPUUserUpdateChoice) {
        let answer = reply
        reply = nil
        answer?(choice)
    }

    // MARK: - SPUUserDriver

    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping @Sendable (SUUpdatePermissionResponse) -> Void) {
        // Checks are on in Info.plist; no profile of the Mac is ever sent.
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: true, sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        self.cancellation = cancellation
        show(.checking)
    }

    func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        self.reply = reply
        cancellation = nil
        model.version = appcastItem.displayVersionString
        model.size = appcastItem.contentLength
        model.alreadyDownloaded = state.stage != .notDownloaded
        model.choice = .install
        model.notes = Self.notes(of: appcastItem)
        show(.found, focus: state.userInitiated)
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {
        // The feed carries the notes inside the item; one a feed only links to is read the same way.
        guard model.notes.isEmpty, let text = String(data: downloadData.data, encoding: .utf8), !downloadData.mimeType.map({ $0.contains("html") }).orFalse else { return }
        model.notes = ChangelogRelease.parse("## x\n" + text).first?.groups.map { (heading: $0.heading, items: $0.items) } ?? []
    }

    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {}

    func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        self.acknowledgement = acknowledgement
        show(.upToDate)
    }

    func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        self.acknowledgement = acknowledgement
        model.message = Self.sentence(for: error)
        show(.error)
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        self.cancellation = cancellation
        model.received = 0
        model.expected = 0
        show(.downloading)
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) { model.expected = expectedContentLength }

    func showDownloadDidReceiveData(ofLength length: UInt64) { model.received += length }

    func showDownloadDidStartExtractingUpdate() {
        cancellation = nil
        show(.preparing)
    }

    func showExtractionReceivedProgress(_ progress: Double) {}

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        self.reply = reply
        show(.ready)
    }

    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {
        retryQuit = retryTerminatingApplication
        show(.installing)
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        hide()
        acknowledgement()
    }

    func dismissUpdateInstallation() {
        hide()
        guard retrying else { return }
        retrying = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.updater?.checkForUpdates() }
    }

    func showUpdateInFocus() {
        NSApp.activate()
        panel?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Words

    /// What the feed says changed, in the item itself: markdown, as release.sh writes it.
    private static func notes(of item: SUAppcastItem) -> [(heading: String, items: [String])] {
        guard let text = item.itemDescription, item.itemDescriptionFormat?.lowercased() != "html" else { return [] }
        return ChangelogRelease.parse("## x\n" + text).first?.groups.map { (heading: $0.heading, items: $0.items) } ?? []
    }

    /// One plain sentence, whatever went wrong.
    private static func sentence(for error: any Error) -> String {
        let ns = error as NSError
        let network = ns.domain == NSURLErrorDomain
            || (ns.domain == SUSparkleErrorDomain && [Int(SUError.downloadError.rawValue), Int(SUError.appcastError.rawValue)].contains(ns.code))
        return network ? "The download stopped. Check your connection and try again."
            : "Something went wrong while updating. Try again in a moment."
    }
}

private extension Optional where Wrapped == Bool {
    var orFalse: Bool { self ?? false }
}

/// Above other windows, takes keys, and has no frame of macOS's: the dialog draws itself.
private final class UpdatePanel: NSPanel {
    var escape: () -> Void = {}

    init(contentRect: CGRect) {
        super.init(contentRect: contentRect, styleMask: [.borderless], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        level = .floating
        title = "Vega update"   // for VoiceOver
        isMovableByWindowBackground = true
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { escape() }
}
