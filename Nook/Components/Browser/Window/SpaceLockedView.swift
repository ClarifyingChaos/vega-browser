// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceLockedView.swift
//  Nook
//
//  What a window shows in place of a locked space's pages.
//

import NookDesign
import NookUI
import NookWeb
import SwiftUI

struct SpaceLockedView: View {
    let spaceID: UUID
    @Environment(TabsController.self) private var tabs
    @State private var failed = false

    private var name: String { tabs.space(spaceID)?.name ?? "This space" }

    var body: some View {
        VStack(spacing: NookDesign.Spacing.md) {
            NookSymbol("lock", size: 28).foregroundStyle(.secondary)
            Text("\(name) is locked").font(NookDesign.Font.title)
            Text(failed ? "Not unlocked. Try again." : "Unlock with Touch ID to see its tabs")
                .font(NookDesign.Font.secondary)
                .foregroundStyle(.secondary)
            Button("Unlock") {
                Task { failed = !(await SpaceLock.shared.unlock(spaceID, name: name)) }
            }
            .buttonStyle(.vegaProminent)
            .keyboardShortcut(.defaultAction)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(NookDesign.Surface.page)
    }
}
