// Licensed under GPL-3.0. See LICENSE.
//
//  SearchEngines.swift
//  NookUI
//
//  FORK: Settings > General > Search as one list to pick from, and the Add Search Engine sheet.
//

import SwiftUI
import NookDesign
import NookSettings

/// Every engine as a row to choose, the built-in ones first.
struct SearchEngineList: View {
    @Environment(NookSettingsService.self) private var settings

    /// Engines that say they keep no search profile of a person.
    private static let privacyFocused: Set<SearchProvider> = [.duckDuckGo, .brave, .kagi]

    var body: some View {
        ForEach(SearchProvider.allCases) { provider in
            row(provider.rawValue, name: provider.displayName, detail: provider.host,
                tag: Self.privacyFocused.contains(provider) ? "Privacy focused" : nil)
        }
        ForEach(settings.customSearchEngines) { engine in
            HStack(spacing: NookDesign.Spacing.md) {
                row(engine.id.uuidString, name: engine.name, detail: URL(string: engine.urlTemplate.replacingOccurrences(of: "%@", with: ""))?.host ?? engine.urlTemplate,
                    // Saved by a version that did not check the address.
                    tag: engine.urlTemplate.lowercased().hasPrefix("https://") ? nil : "Not encrypted", warns: true)
                Button {
                    if settings.searchEngineId == engine.id.uuidString { settings.searchEngineId = SearchProvider.duckDuckGo.rawValue }
                    settings.customSearchEngines.removeAll { $0.id == engine.id }
                } label: {
                    NookSymbol("trash", size: 17)
                }
                .buttonStyle(NookIconButtonStyle(size: NookDesign.Size.iconButton, radius: NookDesign.Radius.sm))
                .vegaHelp("Remove \(engine.name)")
                .accessibilityLabel("Remove \(engine.name)")
            }
        }
    }

    private func row(_ id: String, name: String, detail: String, tag: String?, warns: Bool = false) -> some View {
        let chosen = settings.searchEngineId == id
        return Button {
            settings.searchEngineId = id
        } label: {
            HStack(spacing: NookDesign.Spacing.lg) {
                Text(name.prefix(1).uppercased())
                    .font(NookDesign.Font.secondary.weight(.semibold))
                    .frame(width: 26, height: 26)
                    .background(NookDesign.Radius.shape(NookDesign.Radius.sm).fill(.quaternary))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                    Text(name)
                    Text(detail).font(NookDesign.Font.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                // On the right, beside the choice, so names line up down the list.
                if let tag {
                    Text(tag)
                        .font(NookDesign.Font.micro)
                        .foregroundStyle(warns ? Color.orange : Color.green)
                        .padding(.horizontal, NookDesign.Spacing.sm)
                        .padding(.vertical, NookDesign.Spacing.xxs)
                        .background(NookDesign.Radius.shape(NookDesign.Radius.sm).fill((warns ? Color.orange : Color.green).opacity(NookDesign.Surface.tintOpacity)))
                }
                Image(systemName: chosen ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(chosen ? NookDesign.Surface.accent : Color.secondary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Add Search Engine

struct CustomSearchEngineEditor: View {
    let onSave: (CustomSearchEngine) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var address = ""

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var template: Result<String, CustomSearchEngine.TemplateError> { CustomSearchEngine.template(from: address) }

    var body: some View {
        VegaDialogLayout("Add search engine", "%s stands for your words", symbol: "magnifyingglass") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: NookDesign.Spacing.sm, alignment: .leading)], alignment: .leading, spacing: NookDesign.Spacing.sm) {
                ForEach(CustomSearchEngine.popular, id: \.name) { engine in
                    Button(engine.name) {
                        name = engine.name
                        address = engine.template
                    }
                    .buttonStyle(VegaChipStyle(on: address == engine.template))
                }
            }
            TextField("Name", text: $name)
            TextField("Search address", text: $address, prompt: Text(verbatim: "https://example.com/search?q=%s"))
                .autocorrectionDisabled()
            if !address.isEmpty, case .failure(let error) = template {
                Text(error.rawValue).font(NookDesign.Font.secondary).foregroundStyle(NookDesign.Surface.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } buttons: {
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("Add") {
                guard case .success(let value) = template else { return }
                onSave(CustomSearchEngine(name: trimmedName, urlTemplate: value))
                dismiss()
            }
            .buttonStyle(.vegaDialogMain).keyboardShortcut(.defaultAction)
            .disabled(trimmedName.isEmpty || (try? template.get()) == nil)
        }
    }
}
