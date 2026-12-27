// Licensed under GPL-3.0. See LICENSE.
//
//  DialogManager.swift
//  Nook
//
//  Created by Maciek Bagiński on 04/08/2025.
//

import Observation
import SwiftUI
import NookDesign
import NookUI

@MainActor
@Observable
class DialogManager {
    var isVisible: Bool = false
    var activeDialog: AnyView?
    var closesOnBackdropClick = true
    /// The Settings window, and whether the dialog showing was asked for there: it shows where it was asked for.
    @ObservationIgnored weak var settingsWindow: NSWindow?
    private(set) var inSettings = false

    private var tabKeyMonitor: Any?

    // MARK: - Presentation

    func showDialog<Content: View>(_ dialog: Content, closesOnBackdropClick: Bool = true) {
        activeDialog = AnyView(dialog)
        inSettings = settingsWindow?.isKeyWindow == true
        self.closesOnBackdropClick = closesOnBackdropClick
        isVisible = true
        installTabKeyMonitor()
    }

    func showDialog<Content: View>(@ViewBuilder builder: () -> Content) {
        showDialog(builder())
    }

    func closeDialog() {
        guard isVisible else {
            activeDialog = nil
            return
        }

        isVisible = false
        removeTabKeyMonitor()
        // A dialog shown during the fade (a second extension prompt) must not be cleared with it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard self?.isVisible == false else { return }
            self?.activeDialog = nil
        }
    }

    // MARK: - Tab Key Blocking

    private func installTabKeyMonitor() {
        guard tabKeyMonitor == nil else { return }
        tabKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 48 {
                NSSound.beep()
                return nil
            }
            return event
        }
    }

    private func removeTabKeyMonitor() {
        if let monitor = tabKeyMonitor {
            NSEvent.removeMonitor(monitor)
            tabKeyMonitor = nil
        }
    }
}

/// The ground a dialog stands on over a page. What is in it lays itself out (`VegaDialogLayout`).
struct DialogCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        let shape = NookDesign.Radius.shape(NookDesign.Tab.panelRadius)
        content
            // Solid, not glass: over a busy page the clear surface left the words and buttons unreadable.
            // The shadow is the ground's alone: on the whole card, every box and button in it cast one too.
            .background { shape.fill(.vegaPanel).nookElevation(.dialog) }
            .overlay(shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75))
    }
}
