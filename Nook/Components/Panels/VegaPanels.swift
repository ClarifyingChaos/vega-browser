// Licensed under GPL-3.0. See LICENSE.
//
//  VegaPanels.swift
//  Nook
//
//  FORK: small utility windows (Task Manager, Privacy Report, Feature Tour), one of each, reopened in front.
//

import AppKit
import SwiftUI
import NookDesign

@MainActor
final class VegaPanels {
    static let shared = VegaPanels()
    private var windows: [String: NSWindow] = [:]

    func show<Content: View>(_ id: String, title: String, size: CGSize, resizable: Bool = true,
                            appearance: NSAppearance.Name? = nil, @ViewBuilder content: () -> Content) {
        if let window = windows[id] {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        if resizable { style.insert(.resizable) }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: style, backing: .buffered, defer: false)
        // Vega's own window, as Settings is: its page colour up to the top, and its controls.
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(NookDesign.Surface.page)
        window.contentViewController = NSHostingController(rootView: content()
            .vegaText()
            .buttonStyle(.vega)
            .toggleStyle(.vega)
            .scrollContentBackground(.hidden)
            .background(NookDesign.Surface.page))
        window.title = title
        window.appearance = appearance.flatMap(NSAppearance.init(named:))
        // An empty toolbar gives the taller unified title bar the Settings window has; a bare title bar is thin.
        window.toolbar = NSToolbar(identifier: "VegaPanelToolbar")
        window.toolbarStyle = .unifiedCompact
        // The hosting controller sizes the window to the view's minimum; open at the intended size instead.
        window.setContentSize(size)
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("VegaPanel7-\(id)")
        if !window.setFrameUsingName("VegaPanel7-\(id)") { window.center() }
        windows[id] = window
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.windows[id] = nil }
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close(_ id: String) { windows[id]?.close() }
}

extension BrowserManager {
    func showTaskManager() {
        VegaPanels.shared.show("taskManager", title: "Task Manager", size: CGSize(width: 640, height: 520)) {
            TaskManagerView().environmentObject(self)
        }
    }

    func showPrivacyReport() {
        VegaPanels.shared.show("privacyReport", title: "Privacy Report", size: CGSize(width: 700, height: 920)) {
            PrivacyReportView().environmentObject(self)
        }
    }

    /// The first launch's setup, again, in a window of its own.
    func showSetup() {
        guard let settings = nookSettings else { return }
        // Dark whatever the Mac is set to: setup's blue is, and its title sits on it.
        VegaPanels.shared.show("setup", title: "Vega Setup", size: CGSize(width: 900, height: 720), resizable: false,
                               appearance: .darkAqua) {
            OnboardingView(onDone: { VegaPanels.shared.close("setup") })
                .ignoresSafeArea()
                .environment(\.nookSettings, settings)
                .environment(settings)
                .environmentObject(self)
                .environment(tabs)
        }
    }

    func showFeatureTour() {
        VegaPanels.shared.show("featureTour", title: "Welcome to Vega", size: CGSize(width: 620, height: 520), resizable: false) {
            FeatureTourView().environmentObject(self)
        }
    }
}
