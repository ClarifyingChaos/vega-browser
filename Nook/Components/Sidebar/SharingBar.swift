// Licensed under GPL-3.0. See LICENSE.
//
//  SharingBar.swift
//  Nook
//
//  What a Chromium page is being shown, above the sidebar's bottom bar: to stop it, or to share this tab instead.
//

import NookDesign
import NookUI
import NookWeb
import SwiftUI

struct SharingBar: View {
    @Environment(\.nookBareCard) private var isBare
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(TabsController.self) private var tabs

    /// A private window's share shows in private windows only.
    static func isShown(in window: BrowserWindowState) -> Bool {
        let share = ChromiumShare.shared
        return share.choice != nil && (window.isIncognito || share.page?.session?.isPrivate != true)
    }

    var body: some View {
        if Self.isShown(in: windowState), let choice = ChromiumShare.shared.choice {
            let share = ChromiumShare.shared
            let here = windowState.selectedItemID.flatMap { tabs.session(for: $0)?.chromium as? ChromiumTabPage }
            VStack(spacing: NookDesign.Spacing.lg) {
                HStack(spacing: 10) {
                    DialogTile(symbol: choice.kind == .tab ? "macwindow" : "display")
                    VStack(alignment: .leading, spacing: 1) {
                        Text(here != nil && here === share.source ? "Sharing this tab" : "Sharing \(share.name)").font(NookDesign.Font.label)
                        Text("with \(choice.host)\(choice.audio ? ", with audio" : "")").font(NookDesign.Font.secondary).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                VStack(spacing: NookDesign.Spacing.md) {
                    if let here, share.canShowInstead(here) {
                        Button { here.send("shareInstead") } label: { Text("Share This Tab Instead").frame(maxWidth: .infinity) }
                            .buttonStyle(.vegaProminent)
                    }
                    Button { share.stop() } label: { Text("Stop Sharing").frame(maxWidth: .infinity) }
                        .buttonStyle(.vega)
                }
            }
            .foregroundStyle(Color.primary)
            .padding(NookDesign.Spacing.lg)
            .sidebarBoxSurface(in: NookDesign.Radius.shape(NookDesign.Tab.folderRadius), bare: isBare)
            .padding(.horizontal, NookDesign.Spacing.sidebarInset)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Sharing")
        }
    }
}
