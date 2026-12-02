// Licensed under GPL-3.0. See LICENSE.
//
//  BlockedPopupButton.swift
//  Nook
//
//  Shown in the address field, or the icon sidebar, only after a pop-up was blocked: it opens Site Controls, which says
//  which. Its notice (PopupNoticeOverlay) opens from here by itself.
//

import NookDesign
import NookUI
import NookWeb
import SwiftUI

struct BlockedPopupButton: View {
    @Environment(BrowserWindowState.self) private var windowState
    /// False where the Site Controls button is already there to hang the panel from.
    var anchorsPanel = false

    var body: some View {
        let button = Button("Pop-up Blocked", nookIcon: "macwindow.badge.plus") {
            withAnimation(NookDesign.Motion.spring) {
                windowState.isExtensionLibraryVisible.toggle()
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(NookIconButtonStyle(size: NookDesign.Size.iconButton, radius: NookDesign.Radius.sm))
        .foregroundStyle(Color.primary)
        .overlay(alignment: .topTrailing) {
            Circle().fill(NookDesign.Surface.danger).frame(width: 8, height: 8).padding(NookDesign.Spacing.xs).allowsHitTesting(false)
        }
        .vegaHelp("Pop-up blocked")
        .anchorPreference(key: PopupFlagAnchorKey.self, value: .bounds) { $0 }
        if anchorsPanel {
            button.transformAnchorPreference(key: ExtensionLibraryAnchorKey.self, value: .bounds) { $0 = $1 }
        } else {
            button
        }
    }
}
