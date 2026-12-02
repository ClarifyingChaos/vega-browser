// Licensed under GPL-3.0. See LICENSE.
//
//  GenericSuggestionItem.swift
//  Nook
//
//  Created by Maciek Bagiński on 18/08/2025.
//

import SwiftUI
import NookDesign

/// A command bar row: the icon, the title, and at the end what the chosen row does, or an address.
struct PaletteRow<Icon: View>: View {
    let title: String
    var end: String? = nil
    var hint: String? = nil
    let isSelected: Bool
    @ViewBuilder let icon: Icon

    var body: some View {
        HStack(spacing: 10) {
            icon.frame(width: 16, height: 16)
            Text(title)
                .font(NookDesign.Font.body)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: NookDesign.Spacing.lg)
            if isSelected, let hint {
                Text(hint).font(NookDesign.Font.ui(12, .semibold)).foregroundStyle(.secondary).fixedSize()
            } else if let end {
                Text(end).font(NookDesign.Font.body).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).frame(maxWidth: 160, alignment: .trailing)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct GenericSuggestionItem: View {
    let icon: Image
    let text: String
    var end: String? = nil
    var hint: String? = nil
    var isSelected: Bool = false

    var body: some View {
        PaletteRow(title: text, end: end, hint: hint, isSelected: isSelected) {
            icon.resizable().scaledToFit().foregroundStyle(.secondary)
        }
    }
}
