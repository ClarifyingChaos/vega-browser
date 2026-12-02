// Licensed under GPL-3.0. See LICENSE.
//
//  TabSuggestionItem.swift
//  Nook
//
//  Created by Maciek Bagiński on 18/08/2025.
//

import SwiftUI
import NookDesign
import NookWeb
import NookUI

struct TabSuggestionItem: View {
    let tab: SearchManager.TabMatch
    var isSelected: Bool = false

    var body: some View {
        // FORK: another space's tab names its space.
        PaletteRow(title: tab.title, end: tab.otherSpaceName, hint: "\(tab.otherSpaceName ?? "Switch to tab")  \u{21A9}", isSelected: isSelected) {
            tab.favicon.resizable().scaledToFit().foregroundStyle(.secondary)
        }
    }
}
