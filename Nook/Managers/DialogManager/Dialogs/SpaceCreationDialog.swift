// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceCreationDialog.swift
//  Nook
//
//  Created by Maciek Bagiński on 04/08/2025.
//

import AppKit
import SwiftUI
import NookDesign
import NookUI

struct SpaceCreationDialog: View {
    let onCreate: (String, String) -> Void
    let onCancel: () -> Void

    @State private var name = ""
    @State private var accentHex = SpaceAccent.defaultHex

    init(onCreate: @escaping (String, String) -> Void, onCancel: @escaping () -> Void) {
        self.onCreate = onCreate
        self.onCancel = onCancel
    }

    var body: some View {
        DialogCard {
            VegaDialogLayout("New space", "With its own tabs", symbol: "square.grid.2x2") {
                TextField("Name", text: $name)
                SpaceAccentPicker(selectedHex: $accentHex)
            } buttons: {
                Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction)
                Button("Create") { onCreate(name.trimmingCharacters(in: .whitespacesAndNewlines), accentHex) }
                    .buttonStyle(.vegaDialogMain).keyboardShortcut(.defaultAction)
            }
        }
    }
}
