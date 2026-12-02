// Licensed under GPL-3.0. See LICENSE.
//
//  ZoomPopupView.swift
//  Nook
//
//  Created by Jonathan Caudill on 13/10/2025.
//

import SwiftUI
import NookDesign
import NookUI

struct ZoomPopupView: View {
    var zoomManager: ZoomManager
    let onZoomIn: () -> Void
    let onZoomOut: () -> Void
    let onZoomReset: () -> Void
    let onDismiss: () -> Void

    @State private var isVisible = false
    @State private var hideTimer: Timer?

    var body: some View {
        // Just the three controls: - button, percentage, + button
        HStack(spacing: NookDesign.Spacing.xs) {
            Button { onZoomOut(); resetHideTimer() } label: { NookSymbol("minus", size: 14) }
                .buttonStyle(NookIconButtonStyle(size: NookDesign.Size.barControl))
                .accessibilityLabel("Zoom Out")
                .disabled(zoomManager.isAtMinimumZoom)

            // Clicked, it goes back to 100%.
            Button { onZoomReset(); resetHideTimer() } label: {
                Text(zoomManager.getZoomPercentageDisplay())
                    .font(NookDesign.Font.label.monospacedDigit())
                    .frame(minWidth: 56, minHeight: NookDesign.Size.barControl)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button { onZoomIn(); resetHideTimer() } label: { NookSymbol("plus", size: 14) }
                .buttonStyle(NookIconButtonStyle(size: NookDesign.Size.barControl))
                .accessibilityLabel("Zoom In")
                .disabled(zoomManager.isAtMaximumZoom)
        }
        .vegaBar()
        .scaleEffect(isVisible ? 1.0 : 0.96)
        .opacity(isVisible ? 1.0 : 0.0)
        .animation(NookDesign.Motion.spring, value: isVisible)
        .onAppear {
            isVisible = true
            startHideTimer()
        }
        .onChange(of: zoomManager.currentZoomLevel) {
            resetHideTimer()
        }
        .onDisappear {
            hideTimer?.invalidate()
        }
    }

    // MARK: - Timer Management

    private func startHideTimer() {
        hideTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { _ in
            onDismiss()
        }
    }

    private func resetHideTimer() {
        hideTimer?.invalidate()
        startHideTimer()
    }
}

// MARK: - Preview

#Preview {
    ZoomPopupView(
        zoomManager: ZoomManager(),
        onZoomIn: {},
        onZoomOut: {},
        onZoomReset: {},
        onDismiss: {}
    )
    .padding()
    .background(Color.gray.opacity(0.3))
}

