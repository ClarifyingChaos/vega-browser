// Licensed under GPL-3.0. See LICENSE.
//
//  SplitHalfLabel.swift
//  NookUI
//
//  One half of the sidebar's split row: everything but the drag source, which is an
//  AppKit view the app wraps around this.
//

import SwiftUI
import NookDesign
import NookTabsCore
import NookWeb

public struct SplitHalfLabel: View {
    let item: Item
    /// The favicon alone; closing is on the right-click menu.
    var compact = false

    @State private var isHovering: Bool = false
    @State private var isCloseHovering: Bool = false
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.tabActions) private var actions

    public init(item: Item, compact: Bool = false) {
        self.item = item
        self.compact = compact
    }

    public var body: some View {
        let title = tabs.title(for: item)
        let session = tabs.session(for: item.id)
        Button(action: { tabs.select(item.id, in: windowState) }) {
            HStack(spacing: NookDesign.Tab.iconInset) {
                ItemFavicon(item: item, session: session)
                    .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
                if !compact {
                    Text(title)
                        .font(NookDesign.Tab.font)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: NookDesign.Spacing.xs)
                    if isHovering {
                        Button(action: { tabs.close(item.id) }) {
                            NookSymbol("xmark", size: 15)
                                .font(NookDesign.Font.secondary)
                                .foregroundColor(.primary)
                                .frame(width: NookDesign.Size.rowButton, height: NookDesign.Size.rowButton)
                                .background(isCloseHovering ? NookDesign.Surface.fillPressed : Color.clear)
                                .clipShape(NookDesign.Radius.shape(NookDesign.Radius.sm))
                        }
                        .buttonStyle(PlainButtonStyle())
                        .onHoverTracking { state in
                            isCloseHovering = state
                        }
                    }
                }
            }
            .padding(.leading, compact ? 0 : NookDesign.Tab.iconInset)
            .padding(.trailing, compact ? 0 : isHovering ? NookDesign.Tab.buttonInset : NookDesign.Tab.textInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel(title)
        .onHoverTracking { hovering in
            withAnimation(NookDesign.Motion.hover(hovering)) {
                isHovering = hovering
            }
        }
        .vegaContextMenu {
            TabContextMenu(itemID: item.id, context: .split)
                .environment(windowState)
                .environment(tabs)
                .environment(\.tabActions, actions)
        }
        .background(isHovering ? NookDesign.Surface.hover : Color.clear)
    }
}
