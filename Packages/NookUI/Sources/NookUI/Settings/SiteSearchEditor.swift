// Licensed under GPL-3.0. See LICENSE.
//
//  SiteSearchEditor.swift
//  Nook
//
//  Created by Maciek Bagiński on 03/08/2025.
//

import NookSettings
import SwiftUI
import NookDesign

struct SiteSearchEntryEditor: View {
    let entry: SiteSearchEntry?
    let onSave: (SiteSearchEntry) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var domain: String = ""
    @State private var searchURLTemplate: String = ""
    @State private var colorHex: String = "#666666"

    var body: some View {
        VegaDialogLayout(entry == nil ? "Add site search" : "Edit site search", "{query} stands for your words", symbol: "magnifyingglass") {
            TextField("Name", text: $name)
            TextField("Site", text: $domain, prompt: Text(verbatim: "youtube.com"))
            TextField("Search address", text: $searchURLTemplate)
            TextField("Colour", text: $colorHex, prompt: Text(verbatim: "Colour, #E62617"))
        } buttons: {
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("Save") {
                onSave(SiteSearchEntry(
                    id: entry?.id ?? UUID(),
                    name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                    domain: domain.trimmingCharacters(in: .whitespacesAndNewlines),
                    searchURLTemplate: searchURLTemplate.trimmingCharacters(in: .whitespacesAndNewlines),
                    colorHex: colorHex.trimmingCharacters(in: .whitespacesAndNewlines)
                ))
                dismiss()
            }
            .buttonStyle(.vegaDialogMain).keyboardShortcut(.defaultAction)
            .disabled(name.isEmpty || domain.isEmpty || searchURLTemplate.isEmpty)
        }
        .onAppear {
            if let entry {
                name = entry.name
                domain = entry.domain
                searchURLTemplate = entry.searchURLTemplate
                colorHex = entry.colorHex
            }
        }
    }
}

// MARK: - Site Search Color

extension SiteSearchEntry {
    /// The swatch colour stored on the entry as a hex string.
    public var color: Color {
        Color(hex: colorHex)
    }
}
