// Licensed under GPL-3.0. See LICENSE.
//
//  VegaPresentation.swift
//  NookUI
//
//  `popover` and `sheet` in Vega's shapes: a pop-up in the space's colour, and a sheet with Vega's ground and corner.
//

import SwiftUI
import NookDesign

public extension View {
    /// `popover(isPresented:)` as the sidebar's pop-up, which places itself: `arrowEdge` is not needed.
    @ViewBuilder
    func vegaPopover<Content: View>(isPresented: Binding<Bool>, arrowEdge: Edge? = nil,
                                    @ViewBuilder content: @escaping () -> Content) -> some View {
        #if os(macOS)
        modifier(VegaPopoverModifier(isPresented: isPresented, popup: content))
        #else
        popover(isPresented: isPresented, content: content)
        #endif
    }

    func vegaSheet<Content: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
                                  @ViewBuilder content: @escaping () -> Content) -> some View {
        sheet(isPresented: isPresented, onDismiss: onDismiss) { content().vegaSheetShape() }
    }

    func vegaSheet<Item: Identifiable, Content: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
                                                      @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        sheet(item: item, onDismiss: onDismiss) { content($0).vegaSheetShape() }
    }

    private func vegaSheetShape() -> some View {
        vegaText()
            .buttonStyle(.vega)
            .presentationCornerRadius(NookDesign.Tab.panelRadius)
            .presentationBackground(.vegaPanel)
    }
}

#if os(macOS)
private struct VegaPopoverModifier<Popup: View>: ViewModifier {
    @Binding var isPresented: Bool
    let popup: () -> Popup
    @Environment(\.self) private var environment

    func body(content: Content) -> some View {
        content.sidebarPopup(isPresented: $isPresented, tint: environment.vegaPanelColour) {
            popup().tint(environment.vegaPanelSelection)
        }
    }
}
#endif
