// Licensed under GPL-3.0. See LICENSE.
//
//  TabsController+macOS.swift
//  Nook
//
//  The AppKit half of the tab model: the alert shown when the tab files could not be read.
//

import AppKit
import NookUI
import NookWeb

extension TabsController {
    private static var launchObserver: NSObjectProtocol?

    /// Shown once the app has finished launching, so it never blocks startup.
    static func presentReadOnlyAlert(reason: String, directory: URL) {
        let show = { @MainActor in
            let alert = VegaAlert()
            alert.alertStyle = .warning
            alert.messageText = "Couldn\u{2019}t load your tabs"
            alert.informativeText = "Changes won\u{2019}t be saved: \(reason)"
            alert.symbol = "exclamationmark.triangle"
            alert.danger = true
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Show Files")
            if alert.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.activateFileViewerSelecting([directory]) }
        }
        if NSRunningApplication.current.isFinishedLaunching {
            Task { @MainActor in show() }
            return
        }
        launchObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didFinishLaunchingNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                if let observer = launchObserver { NotificationCenter.default.removeObserver(observer) }
                launchObserver = nil
                show()
            }
        }
    }
}
