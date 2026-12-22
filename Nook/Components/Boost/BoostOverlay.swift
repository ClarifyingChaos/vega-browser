// Licensed under GPL-3.0. See LICENSE.
//
//  BoostOverlay.swift
//  Nook
//

import SwiftUI
import NookDesign
import NookSettings
import NookTweaks
import NookUI
import NookWeb

/// The Boost panel, drawn in the window over the page's top-right corner. Only the panel takes
/// clicks, so the page stays usable for Zap. In-window like `ExtensionLibraryOverlay`.
struct BoostOverlay: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState

    private var session: PageSession? { browserManager.tabs.selectedSession(in: windowState) }

    var body: some View {
        content.task(id: windowState.isBoostPanelVisible) { await browserManager.nookSettings?.waitForBoosts() }
    }

    @ViewBuilder private var content: some View {
        if windowState.isBoostPanelVisible, let settings = browserManager.nookSettings, settings.boostsLoaded, let session,
           case let host = Boost.normalizeHost(session.url.host ?? ""), !host.isEmpty
        {
            BoostPanel(
                settings: settings,
                host: host,
                onPreview: { draft in session.showBoosts(settings: settings, draft: draft) },
                onZap: {
                    let picked = try? await ShownPage(session)?.callAsyncJavaScript(BoostTweaks.zapJS, arguments: [:], in: BoostTweaks.zapWorld)
                    return (picked as? String).flatMap { $0.isEmpty ? nil : $0 }
                },
                onCancelZap: { Task { try? await ShownPage(session)?.evaluateJavaScript(BoostTweaks.cancelPickScript, in: BoostTweaks.zapWorld) } },
                onFinish: { close(session, settings) }
            )
            // A different site is a different panel, with its own draft.
            .id(host)
            .nookGlassSurface(in: NookDesign.Radius.shape(NookDesign.Tab.panelRadius))
            .padding(NookDesign.Spacing.lg)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(.top, NookDesign.Size.row)
            .transition(.opacity)
            .onChange(of: windowState.selectedItemID) { _, _ in close(session, settings) }
        }
    }

    /// Whatever was not saved goes away: the page shows the saved Boosts again, and the zap list
    /// catches up with them.
    private func close(_ session: PageSession, _ settings: NookSettingsService) {
        session.showBoosts(settings: settings)
        BoostTweaks.syncZapList(settings: settings, blocker: browserManager.contentBlockerManager)
        windowState.isBoostPanelVisible = false
    }
}
