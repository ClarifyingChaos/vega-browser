// Licensed under GPL-3.0. See LICENSE.
//
//  CallWindowQuestion.swift
//  Nook
//
//  FORK: Chrome's first-time question, as a call in a Chromium tab is left: may the site open its own small window by itself?
//  It comes where that window will, and nothing opens or is saved until it is answered.
//

import AppKit
import NookDesign
import NookSettings
import NookUI
import SwiftUI

@MainActor
enum CallWindowAsk {
    private static var panel: NSPanel?
    private static var page: String?
    /// shortcut: "Allow this time" lasts until Vega quits, Chrome keeps it for the visit; enough until someone notices.
    private(set) static var allowedThisTime: Set<String> = []

    /// `open` runs when the person allows it. `page` is the call's, whose return to view takes the question away.
    static func show(host: String, page id: String, on screen: NSScreen?, open: @escaping () -> Void) {
        close()
        let view = NSHostingView(rootView: CallWindowQuestion(site: host) { answer in
            switch answer {
            case .always: SitePreferences.shared.update(host) { $0.autoPiP = true }
            case .once: allowedThisTime.insert(host)
            case .never: SitePreferences.shared.update(host) { $0.autoPiP = false }
            }
            close()
            if answer != .never { open() }
        })
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: view.fittingSize), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.contentView = view
        if let area = (screen ?? .main)?.visibleFrame { panel.setFrameOrigin(CGPoint(x: area.maxX - panel.frame.width - 24, y: area.minY + 24)) }
        panel.orderFrontRegardless()
        (self.panel, page) = (panel, id)
    }

    /// Nil: whichever page asked.
    static func close(for id: String? = nil) {
        guard id == nil || id == page else { return }
        panel?.orderOut(nil)
        (panel, page) = (nil, nil)
    }
}

private struct CallWindowQuestion: View {
    enum Answer { case always, once, never }
    let site: String
    let answer: (Answer) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.xs) {
            Text("\(site) wants to").fontWeight(.bold)
            Text("Enter picture-in-picture automatically, so you can use it on top of other tabs and windows.")
                .font(NookDesign.Font.secondary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, NookDesign.Spacing.xs)
            choice("Allow on every visit", .always).buttonStyle(.vegaProminent)
            choice("Allow this time", .once).buttonStyle(.vega)
            choice("Don\u{2019}t allow", .never).buttonStyle(.vega)
        }
        .controlSize(.small)
        .tint(NookDesign.Surface.accent)
        .environment(\.vegaOnBox, true)
        .frame(width: 268)
        .padding(NookDesign.Spacing.lg)
        .background(NookDesign.Surface.card, in: .rect(cornerRadius: NookDesign.Radius.lg, style: .continuous))
        .background(NookDesign.Surface.page, in: .rect(cornerRadius: NookDesign.Radius.lg, style: .continuous))
        .accessibilityElement(children: .contain)
        .environment(\.colorScheme, .dark)
        .vegaText()
    }

    private func choice(_ title: String, _ value: Answer) -> some View {
        Button { answer(value) } label: { Text(title).frame(maxWidth: .infinity) }
    }
}
