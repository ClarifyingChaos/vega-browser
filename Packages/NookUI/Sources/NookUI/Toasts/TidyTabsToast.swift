// Licensed under GPL-3.0. See LICENSE.
//
//  TidyTabsToast.swift
//  Nook
//
//  Shown after Tidy: how many tabs it sorted, and Undo.
//

import SwiftUI
import NookDesign

public struct TidyTabsToast: View {
    let count: Int
    let onUndo: () -> Void
    let onClose: () -> Void
    @State private var isHovering = false

    public init(count: Int, onUndo: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.count = count
        self.onUndo = onUndo
        self.onClose = onClose
    }

    public var body: some View {
        // A toast's bar, ending in its button: no room after it, as `ToastView` keeps for words.
        HStack(spacing: NookDesign.Spacing.xs) {
            ToastIcon(symbol: "wand.and.stars")
            Text("Tidied \(count) tabs").font(NookDesign.Font.body)
            Spacer(minLength: NookDesign.Spacing.lg)
            Button("Undo", action: onUndo).buttonStyle(.vegaProminent)
        }
        .fixedSize(horizontal: true, vertical: false)
        .vegaBar()
        .transition(.toast)
        .onHoverTracking { isHovering = $0 }
        // It leaves on its own, but waits while the pointer is on it.
        .task(id: isHovering) {
            guard !isHovering else { return }
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            onClose()
        }
    }
}
