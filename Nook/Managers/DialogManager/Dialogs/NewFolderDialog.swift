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

struct NewFolderDialog: DialogPresentable {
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

    var dialogWidth: CGFloat? { 360 }

    func dialogHeader() -> DialogHeader { DialogHeader(icon: "folder.badge.plus", title: "New folder") }

    func dialogContent() -> some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.lg) {
            TextField("Folder name", text: $name)
                .textFieldStyle(.vega)
                .focused($focused)
                .onAppear { focused = true }
            HStack(spacing: NookDesign.Spacing.xs) {
                ForEach(Self.suggestions, id: \.self) { suggestion in
                    Button(suggestion) { name = suggestion }
                        .buttonStyle(VegaChipStyle(on: trimmed == suggestion))
                }
            }
        }
    }

    func dialogFooter() -> DialogFooter {
        DialogFooter(rightButtons: [
            DialogButton(text: "Cancel", keyboardShortcut: .escape, action: onCancel),
            DialogButton(text: "Create", variant: .primary, keyboardShortcut: .return, isEnabled: !trimmed.isEmpty) { onCreate(trimmed) },
        ])
    }
}
