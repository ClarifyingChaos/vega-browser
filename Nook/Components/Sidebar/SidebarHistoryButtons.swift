// Licensed under GPL-3.0. See LICENSE.
//
//  SidebarHistoryButtons.swift
//  Nook
//
//  Created by Maciek Bagiński on 30/07/2025.
//
import SwiftUI
import WebKit
import NookDesign
import NookWeb
import NookUI

/// Back, forward and reload in the title row, as separate icon buttons. A sidebar dragged too
/// narrow for them drops them from the row. Stacked in the icon sidebar.
struct SidebarHistoryButtons: View {
    var vertical = false
    /// Reload, back, forward: the row of a sidebar on the right.
    var reloadFirst = false
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState

    var body: some View {
        // Stacked, they take the icon sidebar's cells and gaps, so the whole column keeps one rhythm.
        let layout = vertical ? AnyLayout(VStackLayout(spacing: NookDesign.Spacing.rowGap))
            : AnyLayout(HStackLayout(spacing: NookDesign.SidebarChrome.gap))
        layout {
            if reloadFirst { reload }
            arrows
            if !reloadFirst { reload }
        }
        .nookSidebarIconButtons(size: vertical ? NookDesign.Size.iconButton : NookDesign.SidebarChrome.button)
    }

    @ViewBuilder
    private var arrows: some View {
        Button(action: goBack) { AnimatedIcon("arrow-left", fallback: "arrow.left") }
            .accessibilityLabel("Go Back")
            .iconSidebarLabel(vertical ? browserManager.named("Back", .goBack) : nil)
            .disabled(!canGoBack)
            .vegaContextMenu {
                NavigationHistoryContextMenu(historyType: .back, windowState: windowState)
            }
        Button(action: goForward) { AnimatedIcon("arrow-right", fallback: "arrow.right") }
            .accessibilityLabel("Go Forward")
            .iconSidebarLabel(vertical ? browserManager.named("Forward", .goForward) : nil)
            .disabled(!canGoForward)
            .vegaContextMenu {
                NavigationHistoryContextMenu(historyType: .forward, windowState: windowState)
            }
    }

    @ViewBuilder
    private var reload: some View {
        Button(action: reloadOrStop) {
            // No `.symbolEffect(.replace)` here: it held the main thread about 130 ms at each end of a load.
            if session?.isLoading == true {
                AnimatedIcon("error", fallback: "xmark")
            } else {
                AnimatedIcon("rotate-cw", fallback: "arrow.clockwise")
            }
        }
        .accessibilityLabel(session?.isLoading == true ? "Stop Loading" : "Reload")
        .iconSidebarLabel(!vertical ? nil : session?.isLoading == true ? browserManager.named("Stop Loading", .stopLoading)
                          : browserManager.named("Reload", .refresh))
    }

    /// Nil while another window holds the page: its controls stay inert until Move Here.
    private var session: PageSession? {
        browserManager.tabs.controllableSession(in: windowState)
    }

    private var canGoBack: Bool { session?.canGoBackOrReturn ?? false }
    private var canGoForward: Bool { session?.canGoForward ?? false }

    /// This window's own view of the page, so a clone navigates in its window.
    private var windowWebView: WKWebView? {
        session.flatMap { browserManager.webViewCoordinator?.getWebView(for: $0.itemID, in: windowState.id) }
    }

    private func goBack() {
        session?.goBack(in: windowWebView)
    }

    private func goForward() {
        if let webView = windowWebView { webView.goForward() } else { session?.goForward() }
    }

    private func reloadOrStop() {
        if session?.isLoading == true { session?.stop() } else { session?.refresh() }
    }
}
