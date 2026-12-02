// Licensed under GPL-3.0. See LICENSE.
//
//  ShortcutConflictToast.swift
//  Nook
//
//  Created by AI Assistant on 2025.
//
//  Toast notification shown when a keyboard shortcut conflicts between
//  Nook and a website. Informs users they can press again for Nook action.
//

import SwiftUI
import NookDesign

// MARK: - Shortcut Conflict Toast View

public struct ShortcutConflictToast: View {
    /// The shortcut as the user typed it, e.g. "⌘K".
    let shortcut: String
    let websiteName: String
    let nookActionName: String
    
    public init(
        shortcut: String,
        websiteName: String,
        nookActionName: String
    ) {
        self.shortcut = shortcut
        self.websiteName = websiteName
        self.nookActionName = nookActionName
    }

    public var body: some View {
        ToastView {
            HStack(spacing: NookDesign.Spacing.xs) {
                ToastIcon(symbol: "keyboard")

                VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                    // Title: shortcut key used by website
                    HStack(spacing: NookDesign.Spacing.xs) {
                        Text(shortcut)
                            .font(NookDesign.Font.secondary)
                            .foregroundStyle(.primary)
                        Text("used by")
                            .font(NookDesign.Font.caption)
                            .foregroundStyle(.secondary)
                        Text(websiteName)
                            .font(NookDesign.Font.secondary)
                            .foregroundStyle(.primary)
                    }
                    
                    // Subtitle: press again for Nook
                    HStack(spacing: NookDesign.Spacing.xs) {
                        Text("Press again for")
                            .font(NookDesign.Font.caption)
                            .foregroundStyle(.secondary)
                        Text(nookActionName)
                            .font(NookDesign.Font.caption)
                            .foregroundStyle(.primary)
                    }
                }
            }
        }
        .transition(.toast)
    }
}

// MARK: - Preview

#Preview {
    ShortcutConflictToast(
        shortcut: "⌘K",
        websiteName: "Figma",
        nookActionName: "Command Palette"
    )
    .padding()
    .background(Color.gray.opacity(0.3))
}