// Licensed under GPL-3.0. See LICENSE.
//
//  SidebarWhatsNewCard.swift
//  Nook
//
//  Created by Bain Gurley on 22/09/2026.
//

import SwiftUI
import NookDesign
import NookUI
import NookWeb

/// Shown once after an update, in the update notification's slot. The whole card opens the
/// Updates page in Settings; the corner button dismisses it. Either way it is gone until the next version.
struct SidebarWhatsNewCard: View {
    @Environment(\.nookBareCard) private var isBare
    @EnvironmentObject var browserManager: BrowserManager
    @State private var isHovering = false

    var body: some View {
        // The update card owns this slot while an update is pending.
        if let version = browserManager.whatsNewVersion, browserManager.updateAvailability == nil {
            Button {
                browserManager.openSettings(tab: .updates)
                browserManager.whatsNewVersion = nil
            } label: {
                VStack(spacing: NookDesign.Spacing.xxs) {
                    Text("What's new in Vega \(version)")
                        .font(NookDesign.Font.secondary)
                        .foregroundStyle(.primary)
                    Text("See what changed")
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, NookDesign.Spacing.lg)
                .padding(.vertical, isBare ? NookDesign.Spacing.lg : NookDesign.Spacing.md)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .overlay(alignment: .topTrailing) {
                if isHovering {
                    Button {
                        browserManager.whatsNewVersion = nil
                    } label: {
                        NookSymbol("xmark", size: 12)
                            .font(NookDesign.Font.micro)
                            .foregroundStyle(.secondary)
                            .frame(width: NookDesign.Size.cornerButton, height: NookDesign.Size.cornerButton)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss")
                    .padding(NookDesign.Spacing.xs)
                }
            }
            .sidebarCardSurface(bare: isBare)
            .onHoverTracking { isHovering = $0 }
            .animation(NookDesign.Motion.quick, value: isHovering)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }
}
