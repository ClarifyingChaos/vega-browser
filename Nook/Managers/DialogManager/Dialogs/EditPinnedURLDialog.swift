// Licensed under GPL-3.0. See LICENSE.
//
//  EditPinnedURLDialog.swift
//  Nook
//
//  Dialog to edit the home URL of a pinned tab or favorite.
//

import NookUI
import SwiftUI
import NookDesign

struct EditPinnedURLDialog: View {
    let originalURL: String
    let tabDisplayName: String

    @State private var urlText: String

    let onSave: (URL) -> Void
    let onCancel: () -> Void

    /// `url` is the tab's current home URL; `title` names the tab in the header.
    init(
        url: URL,
        title: String,
        onSave: @escaping (URL) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.originalURL = url.absoluteString
        self.tabDisplayName = title
        _urlText = State(initialValue: url.absoluteString)
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var body: some View {
        let trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        DialogCard {
            VegaDialogLayout("Edit address", tabDisplayName, symbol: "link") {
                TextField("Address", text: $urlText)
                if !isValidURL {
                    Text("That isn\u{2019}t an address").font(NookDesign.Font.secondary).foregroundStyle(NookDesign.Surface.danger)
                }
            } buttons: {
                Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction)
                Button("Save") { if let url = URL(string: normalizedURLString) { onSave(url) } }
                    .buttonStyle(.vegaDialogMain).keyboardShortcut(.defaultAction)
                    .disabled(trimmed.isEmpty || !isValidURL || normalizedURLString == originalURL)
            }
        }
    }

    private var isValidURL: Bool {
        let trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        return URL(string: normalizedURLString) != nil
    }

    private var normalizedURLString: String {
        let trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            return trimmed
        }
        return "https://\(trimmed)"
    }
}
