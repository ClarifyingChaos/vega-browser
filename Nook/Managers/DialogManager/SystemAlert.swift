// Licensed under GPL-3.0. See LICENSE.
//
//  SystemAlert.swift
//  Nook
//
//  Plain confirmations go through VegaAlert, which keeps NSAlert's calls and keys.
//  Rich dialogs with their own content stay on DialogManager.
//

import AppKit
import NookUI

@MainActor
enum SystemAlert {
    /// A sheet on the key window when there is one, otherwise app-modal.
    static func present(_ alert: VegaAlert, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            alert.beginSheetModal(for: window, completionHandler: completion)
        } else {
            completion(alert.runModal())
        }
    }

    static func make(_ title: String, _ detail: String, style: NSAlert.Style = .informational, buttons: [String]) -> VegaAlert {
        let alert = VegaAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.alertStyle = style
        buttons.forEach { alert.addButton(withTitle: $0) }
        return alert
    }
}
