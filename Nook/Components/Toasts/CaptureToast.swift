// Licensed under GPL-3.0. See LICENSE.
//
//  CaptureToast.swift
//  Nook
//
//  Shown after a capture: a slim bar with the picture, that it is in the Library and on the clipboard, and Open.
//

import AppKit
import SwiftUI
import NookDesign
import NookUI

struct CaptureToast: View {
    let capture: Download
    let accent: Color
    let onOpen: () -> Void

    private let visibleFor: Duration = .seconds(7)
    @State private var isHovering = false

    private struct Wait: Hashable {
        let capture: UUID
        let isHovering: Bool
    }

    var body: some View {
        HStack(spacing: NookDesign.Spacing.lg) {
            if let file = capture.destinationURL, let image = NSImage(contentsOf: file) {
                // The whole picture, never a cut-out of it.
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 52, height: 40)
                    .background(NookDesign.Surface.fill)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Saved to Library")
                    .font(NookDesign.Font.label)
                Text("Copied to the clipboard")
                    .font(NookDesign.Font.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button(action: onOpen) {
                Text("Open")
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(.white)
                    .padding(.horizontal, NookDesign.Spacing.lg)
                    .padding(.vertical, NookDesign.Spacing.sm)
                    .background(NookDesign.Surface.accent, in: NookDesign.Radius.shape(NookDesign.Tab.radius))
            }
            .buttonStyle(.plain)
            .vegaHelp("Open in Library")
        }
        .padding(NookDesign.Spacing.md)
        .frame(width: 300)
        .captureSurface(accent)
        .environment(\.colorScheme, .dark)
        .onHoverTracking { isHovering = $0 }
        // It leaves on its own, but waits while the pointer is on it.
        .task(id: Wait(capture: capture.id, isHovering: isHovering)) {
            guard !isHovering else { return }
            do { try await Task.sleep(for: visibleFor) } catch { return }
            if CaptureLibrary.shared.latest?.id == capture.id { CaptureLibrary.shared.dismissLatest() }
        }
    }
}
