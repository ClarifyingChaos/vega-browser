// Licensed under GPL-3.0. See LICENSE.
//
//  LinksSettingsView.swift
//  Nook
//

import NookSettings
import NookTabsCore
import SwiftUI
import NookDesign
import NookTweaks
import NookWeb

public struct LinksSettingsView: View {
    @Environment(NookSettingsService.self) var nookSettings
    @Environment(TabsController.self) private var tabs
    @Environment(\.siteRouting) private var siteRouting

    @State private var showingAddSheet = false
    @State private var editingRule: SiteRoutingRule?

    public init() {}

    public var body: some View {
        @Bindable var settings = nookSettings

        Form {
            #if os(macOS)
            Section {
                VegaPicker("Open in", selection: $settings.externalLinksInMiniWindow) {
                    Text("Preview").tag(true)
                    Text("New tab in current Space").tag(false)
                }
                .vegaRow("Open in")
            } header: {
                Text("Links from other apps")
            }

            Section {
                Toggle(isOn: $settings.allowNookURLs) {
                    VegaLabel("Allow vega:// links", "Other apps can open pages.")
                }
            }
            #endif

            Section {
                if nookSettings.siteRoutingRules.isEmpty {
                    Text("No rules yet")
                        .foregroundStyle(.tertiary)
                } else {
                    ForEach(nookSettings.siteRoutingRules) { rule in
                        ruleRow(rule)
                    }
                }

                HStack {
                    Button {
                        showingAddSheet = true
                    } label: {
                        Label("Add Rule", nookIcon: "plus")
                    }
                    .buttonStyle(.vega)

                    Spacer()
                }
            } header: {
                Text("Air Traffic Control")
            }
        }
        .formStyle(.vega)
        .vegaSheet(isPresented: $showingAddSheet) {
            RuleEditSheet(
                spaces: tabs.openSpaces.filter { !$0.isAgent },
                rules: nookSettings.siteRoutingRules,
                onSave: { rule in
                    siteRouting?.addRule(rule)
                }
            )
        }
        .vegaSheet(item: $editingRule) { rule in
            RuleEditSheet(
                spaces: tabs.openSpaces.filter { !$0.isAgent },
                rules: nookSettings.siteRoutingRules,
                existingRule: rule,
                onSave: { updated in
                    siteRouting?.updateRule(updated)
                }
            )
        }
    }

    private func ruleRow(_ rule: SiteRoutingRule) -> some View {
        let space = tabs.space(rule.targetSpaceId)

        return LabeledContent {
            HStack(spacing: NookDesign.Spacing.md) {
                Toggle("Enabled", isOn: Binding(
                    get: { rule.isEnabled },
                    set: { newValue in
                        var updated = rule
                        updated.isEnabled = newValue
                        siteRouting?.updateRule(updated)
                    }
                ))
                .toggleStyle(.vega)
                .labelsHidden()

                Button {
                    siteRouting?.deleteRule(id: rule.id)
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .foregroundStyle(NookDesign.Surface.danger)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove Rule")
            }
        } label: {
            VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                HStack(spacing: NookDesign.Spacing.xs) {
                    Text(rule.domain)
                    if let pp = rule.pathPrefix, !pp.isEmpty {
                        Text(pp)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: NookDesign.Spacing.xs) {
                    if let space {
                        // Spaces have no icon; the sidebar identifies them by an
                        // accent dot, so this picker uses the same mark.
                        Circle()
                            .fill(space.accentColor)
                            .frame(width: NookDesign.Spacing.md, height: NookDesign.Spacing.md)
                        Text(space.name)
                            .font(NookDesign.Font.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Space deleted")
                            .font(NookDesign.Font.caption)
                            .foregroundStyle(NookDesign.Surface.danger)
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            editingRule = rule
        }
    }

}

// MARK: - Add/Edit Sheet

private struct RuleEditSheet: View {
    let spaces: [SpaceRecord]
    /// Passed in rather than read from the environment: this is a sheet.
    let rules: [SiteRoutingRule]
    var existingRule: SiteRoutingRule?
    let onSave: (SiteRoutingRule) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var domain: String = ""
    @State private var pathPrefix: String = ""
    @State private var selectedSpaceId: UUID?
    @State private var isEnabled: Bool = true
    @State private var validationError: String?

    var body: some View {
        VStack(spacing: 0) {
            Text(existingRule != nil ? "Edit Rule" : "Add Rule")
                .font(NookDesign.Font.heading)
                .padding(.top, NookDesign.Spacing.xl)
            Form {
                Section("Website") {
                    TextField("Domain (e.g. github.com)", text: $domain)
                        .textFieldStyle(.vega)
                    TextField("Path prefix (optional, e.g. /myorg)", text: $pathPrefix)
                        .textFieldStyle(.vega)
                }

                Section("Destination") {
                    VegaPicker("Space", selection: $selectedSpaceId) {
                        Text("Select a space").tag(nil as UUID?)
                        ForEach(spaces) { space in
                            Text(space.name)
                                .tag(space.id as UUID?)
                        }
                    }
                }

                Section {
                    Toggle("Enabled", isOn: $isEnabled)
                }

                if let error = validationError {
                    Section {
                        Text(error)
                            .foregroundStyle(NookDesign.Surface.danger)
                            .font(NookDesign.Font.caption)
                    }
                }
            }
            .formStyle(.vegaDialog)
            .padding(.horizontal, NookDesign.Spacing.xl)

            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(existingRule != nil ? "Save" : "Add Rule") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(domain.trimmingCharacters(in: .whitespaces).isEmpty || selectedSpaceId == nil)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(NookDesign.Spacing.xl)
        }
        .frame(width: NookDesign.Size.sheetSmallWidth)
        .onAppear {
            if let rule = existingRule {
                domain = rule.domain
                pathPrefix = rule.pathPrefix ?? ""
                selectedSpaceId = rule.targetSpaceId
                isEnabled = rule.isEnabled
            }
        }
    }

    private func save() {
        let normalized = SiteRoutingRule.normalizeDomain(domain)
        guard !normalized.isEmpty else {
            validationError = "Domain is required."
            return
        }

        let pp = pathPrefix.trimmingCharacters(in: .whitespaces)
        let effectivePathPrefix: String? = pp.isEmpty ? nil : pp

        let isDuplicate = rules.contains { existing in
            existing.id != existingRule?.id &&
            existing.domain == normalized &&
            existing.pathPrefix == effectivePathPrefix
        }
        if isDuplicate {
            validationError = "A rule for this domain and path already exists."
            return
        }

        guard let spaceId = selectedSpaceId else {
            validationError = "Please select a target space."
            return
        }

        let rule = SiteRoutingRule(
            id: existingRule?.id ?? UUID(),
            domain: normalized,
            pathPrefix: effectivePathPrefix,
            targetSpaceId: spaceId,
            isEnabled: isEnabled
        )
        onSave(rule)
        dismiss()
    }
}
