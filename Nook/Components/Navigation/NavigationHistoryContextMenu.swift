// Licensed under GPL-3.0. See LICENSE.
//
//  NavigationHistoryContextMenu.swift
//  Nook
//
//  Created by Jonathan Caudill on 01/10/2025.
//

import SwiftUI
import WebKit
import NookDesign
import NookWeb

struct NavigationHistoryContextMenu: View {
    let historyType: HistoryType
    let windowState: BrowserWindowState
    @EnvironmentObject var browserManager: BrowserManager

    enum HistoryType {
        case back
        case forward
    }

    var body: some View {
        // Built on every render: a snapshot kept in @State went stale after in-tab navigation.
        let historyItems = loadHistoryItemsFresh()
        Group {
            if !historyItems.isEmpty {
                ForEach(Array(historyItems.enumerated()), id: \.element.id) { index, item in
                    Button(action: {
                        item.go()
                    }) {
                        HStack(spacing: NookDesign.Spacing.md) {
                            // Directional icon
                            Image(systemName: historyType == .back ? "arrow.backward" : "arrow.forward")
                                .font(NookDesign.Font.caption)
                                .foregroundColor(.secondary)
                                .frame(width: 12)

                            // Title and URL
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.title)
                                    .font(NookDesign.Font.body)
                                    .foregroundColor(.primary)
                                    .lineLimit(1)

                                if let url = item.url {
                                    Text(urlDisplayString(url))
                                        .font(NookDesign.Font.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
            } else {
                Button(action: {}) {
                    Text("No \(historyType == .back ? "back" : "forward") history")
                }
                .disabled(true)
            }
        }
    }

    private func loadHistoryItemsFresh() -> [NavigationHistoryContextMenuItem] {
        guard let tab = browserManager.tabs.controllableSession(in: windowState) else { return [] }
        if let chromium = tab.chromium {
            return (historyType == .back ? tab.chromiumHistory.back : tab.chromiumHistory.forward).map { page in
                NavigationHistoryContextMenuItem(id: page.id, url: page.url, title: page.title.isEmpty ? page.url?.host ?? "Untitled" : page.title) { chromium.go(to: page) }
            }
        }
        // Use assignedWebView as fallback to avoid triggering lazy initialization
        guard let webView = browserManager.webViewCoordinator?.getWebView(for: tab.itemID, in: windowState.id) ?? tab.assignedWebView else { return [] }
        // Observed so the menu rebuilds on each navigation; the back list itself is not observable.
        _ = (tab.url, tab.canGoBack, tab.canGoForward)

        // Nearest page first, both ways.
        let list = webView.backForwardList
        return (historyType == .back ? list.backList.reversed() : list.forwardList).map { item in
            NavigationHistoryContextMenuItem(id: ObjectIdentifier(item), url: item.url, title: item.title ?? item.url.host ?? "Untitled") { webView.go(to: item) }
        }
    }

    private func urlDisplayString(_ url: URL) -> String {
        if let host = url.host {
            return host
        }
        return url.absoluteString.prefix(50) + "..."
    }
}

// MARK: - Navigation History Context Menu Item

/// A page of the engine's own list, so going to it keeps Back and Forward right.
struct NavigationHistoryContextMenuItem: Identifiable {
    let id: AnyHashable
    let url: URL?
    let title: String
    let go: () -> Void
}