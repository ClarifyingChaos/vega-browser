// Licensed under GPL-3.0. See LICENSE.
//
//  CastBar.swift
//  Nook
//
//  FORK: Arc's Cast. A bar above the sidebar's media controls holding the system AirPlay picker.
//  The device list opens from the bar on its own; when it closes (a device picked, or a click
//  elsewhere) the bar goes. shortcut: the list itself is AppKit's popover, so it can reach past
//  the sidebar; AirPlay devices are not exposed to build our own list.
//

import AVKit
import SwiftUI
import NookDesign
import NookWeb
import NookUI

struct CastBar: View {
    @Environment(\.nookBareCard) private var isBare
    @Environment(BrowserWindowState.self) private var windowState

    var body: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            NookSymbol("airplayvideo", size: 19)
                .font(NookDesign.Font.title)
                .foregroundStyle(Color.primary)
            Text("Cast to…")
                .font(NookDesign.Font.secondary)
                .foregroundStyle(Color.primary)
            Spacer(minLength: 0)
            RoutePicker { close() }
                .frame(width: 28, height: 28)
            Button("Close", nookIcon: "xmark", action: close)
                .labelStyle(.iconOnly)
                .buttonStyle(NookIconButtonStyle(size: 24))
                .foregroundStyle(Color.primary)
                .vegaHelp("Close")
        }
        .padding(.horizontal, 10)
        // In a panel of its own the space around it is the same on every side.
        .padding(.vertical, isBare ? 10 : 4)
        .sidebarBoxSurface(in: NookDesign.Radius.shape(NookDesign.Tab.radius), bare: isBare)
        .padding(.horizontal, NookDesign.Spacing.sidebarInset)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Cast")
    }

    private func close() {
        withAnimation(NookDesign.Motion.standard) { windowState.isCastBarVisible = false }
    }
}

/// AVKit's AirPlay button, pressed once when it appears so the list is already open.
private struct RoutePicker: NSViewRepresentable {
    let onEnd: () -> Void

    final class Coordinator: NSObject, AVRoutePickerViewDelegate {
        var onEnd: () -> Void
        init(_ onEnd: @escaping () -> Void) { self.onEnd = onEnd }
        func routePickerViewDidEndPresentingRoutes(_ routePickerView: AVRoutePickerView) { onEnd() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onEnd) }

    func makeNSView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.delegate = context.coordinator
        picker.isRoutePickerButtonBordered = false
        picker.setRoutePickerButtonColor(.labelColor, for: .normal)
        picker.setRoutePickerButtonColor(.labelColor, for: .normalHighlighted)
        // The button is built lazily inside the picker, and the window must be up first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak picker] in
            (picker?.subviews.first { $0 is NSButton } as? NSButton)?.performClick(nil)
        }
        return picker
    }

    func updateNSView(_ picker: AVRoutePickerView, context: Context) { context.coordinator.onEnd = onEnd }
}
