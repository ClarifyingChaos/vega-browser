// Licensed under GPL-3.0. See LICENSE.
//
//  Shortcuts.swift
//  Nook
//
//  Created by Maciek Bagiński on 03/08/2025.
//

import SwiftUI
import NookUI
import NookDesign

struct ShortcutsSettingsView: View {
    @State private var searchText = ""
    @Environment(KeyboardShortcutManager.self) var keyboardShortcutManager

    private var shortcutsByCategory: [ShortcutCategory: [KeyboardShortcut]] {
        let matching = keyboardShortcutManager.shortcuts.filter {
            searchText.isEmpty || $0.action.displayName.localizedCaseInsensitiveContains(searchText)
        }
        return Dictionary(grouping: matching, by: { $0.action.category })
    }

    var body: some View {
        Form {
            Section {
                SidebarMenuSearchField(prompt: "Search shortcuts...", text: $searchText)
            }

            Section {
                Toggle("Detect Website Shortcuts", isOn: Binding(
                    get: { WebsiteShortcutProfile.isFeatureEnabled },
                    set: { WebsiteShortcutProfile.isFeatureEnabled = $0 }
                ))
            }

            ForEach(ShortcutCategory.allCases, id: \.self) { category in
                if let categoryShortcuts = shortcutsByCategory[category], !categoryShortcuts.isEmpty {
                    Section(category.displayName) {
                        ForEach(categoryShortcuts, id: \.action) { shortcut in
                            ShortcutRowView(shortcut: shortcut)
                        }
                    }
                }
            }

            Section {
                HStack {
                    Spacer()
                    Button("Reset to Defaults") {
                        keyboardShortcutManager.resetToDefaults()
                    }
                }
            }
        }
        .formStyle(.vega)
    }
}

// MARK: - Shortcut Row

private struct ShortcutRowView: View {
    let shortcut: KeyboardShortcut
    @Environment(KeyboardShortcutManager.self) var keyboardShortcutManager

    private var keys: KeyCombination? {
        shortcut.isEnabled && !shortcut.keyCombination.key.isEmpty ? shortcut.keyCombination : nil
    }

    var body: some View {
        // FORK: name and keys centred on one line; LabeledContent pinned the name to the top of
        // the taller recorder.
        HStack(alignment: .center) {
            Text(shortcut.action.displayName)
            Spacer(minLength: NookDesign.Spacing.lg)
            if shortcut.isCustomizable {
                ShortcutRecorderView(
                    keyCombination: keys,
                    action: shortcut.action,
                    shortcutManager: keyboardShortcutManager,
                    onRecord: { keyboardShortcutManager.updateShortcut(action: shortcut.action, keyCombination: $0) }
                )
            } else {
                Text(keys?.displayString ?? "None")
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
