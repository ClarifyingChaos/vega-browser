// Licensed under GPL-3.0. See LICENSE.
//
//  NewFolderDialog.swift
//  Nook
//
//  Names a new folder: type one or pick a suggestion.
//

import SwiftUI
import NookDesign
import NookUI

struct NewFolderDialog: View {
    let onCreate: (String) -> Void
    let onCancel: () -> Void

    @State private var name = ""
    @FocusState private var focused: Bool

    private static let suggestions = ["Reading", "Work", "Later", "Ideas"]
    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    init(onCreate: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.onCreate = onCreate
        self.onCancel = onCancel
    }

    var body: some View {
        DialogCard {
            VegaDialogLayout("New folder", "In this space", symbol: "folder.badge.plus") {
                TextField("Name", text: $name)
                    .focused($focused)
                    .onAppear { focused = true }
                HStack(spacing: NookDesign.Spacing.xs) {
                    ForEach(Self.suggestions, id: \.self) { suggestion in
                        Button(suggestion) { name = suggestion }.buttonStyle(VegaChipStyle(on: trimmed == suggestion))
                    }
                }
            } buttons: {
                Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction)
                Button("Create") { onCreate(trimmed) }
                    .buttonStyle(.vegaDialogMain).keyboardShortcut(.defaultAction).disabled(trimmed.isEmpty)
            }
        }
    }
}
