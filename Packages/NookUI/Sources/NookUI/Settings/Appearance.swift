// Licensed under GPL-3.0. See LICENSE.
//
//  Appearance.swift
//  Nook
//
//  Created by Maciek Bagiński on 07/12/2025.
//

import NookDesign
import NookSettings
import NookTabsCore
import NookWeb
import SwiftUI

public struct SettingsAppearanceTab: View {
    @Environment(NookSettingsService.self) var nookSettings
    @Environment(TabsController.self) private var tabs
    @Environment(\.colorScheme) private var colorScheme
    @State private var chosen: UUID?
    @State private var editingTheme = false

    public init() {}

    /// The space the Spaces section changes: the one chosen, else the front window's.
    private var space: SpaceRecord? {
        let current = tabs.activeWindowSession.flatMap { tabs.spaceID(of: $0.itemID) }
        return (chosen ?? current).flatMap { tabs.space($0) }.flatMap { $0.isAgent ? nil : $0 }
            ?? spaces.first
    }

    private var spaces: [SpaceRecord] { tabs.orderedSpaces.filter { !$0.isAgent } }

    /// Light or dark as the theme choice has it; System follows the Mac.
    private var shown: ColorScheme {
        switch nookSettings.appearanceMode {
        case .light: .light
        case .dark: .dark
        case .system: colorScheme
        }
    }

    public var body: some View {
        form
    }

    private var form: some View {
        @Bindable var settings = nookSettings
        let dark = shown == .dark
        return Form {
            #if os(macOS)
            Section {
                WindowPreview(settings: nookSettings, space: space)
                    .environment(\.colorScheme, shown)
                    .accessibilityHidden(true)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            #endif

            Section("Look") {
                Picker("Theme", selection: $settings.appearanceMode) {
                    ForEach(AppearanceMode.allCases) { Text($0.displayName).tag($0) }
                }
                .vegaRow("Theme")
            }

            // Every other row is about the Mac window: a sidebar side, the floating URL bar, a hover
            // preview. None has a touch meaning.
            #if os(macOS)
            Section(dark ? "Dark sidebar" : "Light sidebar") {
                if !settings.chromeGlass {
                    // Below 0.4 the light ground is too pale for its white text.
                    slider("Colour strength", dark ? $settings.sidebarStrengthDark : $settings.sidebarStrengthLight,
                           in: dark ? 0...1 : 0.4...1)
                }
                Picker("Material", selection: $settings.chromeGlass) {
                    Text("Standard").tag(false)
                    Text("Liquid Glass").tag(true)
                }
                .vegaRow("Material")
                if settings.chromeGlass {
                    slider("Frost", $settings.glassFrost)
                    slider("Glass colour", $settings.glassColour)
                }
                Toggle("Translucent space themes", isOn: $settings.themeTranslucency)
            }

            if let space {
                spaceSection(space)
            }

            Section("Sidebar") {
                Picker("Layout", selection: $settings.sidebarIconsOnly) {
                    Text("Icons and titles").tag(false)
                    Text("Icons only").tag(true)
                }
                .vegaRow("Layout")
                Picker("Side", selection: $settings.sidebarPosition) {
                    ForEach(SidebarPosition.allCases) { Text($0.displayName).tag($0) }
                }
                .vegaRow("Side")
                Picker("Window buttons", selection: $settings.windowButtonStyle) {
                    ForEach(WindowButtonStyle.allCases) { Text($0.displayName).tag($0) }
                }
                .vegaRow("Window buttons")
            }

            Section("Page and previews") {
                Toggle("Address bar above the page", isOn: $settings.topBarAddressView)
                Toggle("Hide border around the page", isOn: $settings.hideWebContentBorder)
                Toggle("Show link address on hover", isOn: $settings.showLinkStatusBar)
                Toggle("Preview favorites on hover", isOn: $settings.favoritePreviews)
            }

            Section("Assistant") {
                Toggle("Show the assistant", isOn: $settings.showAIAssistant)
                Picker("Chat opens as", selection: $settings.aiChatFloating) {
                    Text("Sidebar").tag(false)
                    Text("Floating card").tag(true)
                }
                .vegaRow("Chat opens as")
                .disabled(!settings.showAIAssistant)
            }
            #endif
        }
        .pickerStyle(.segmented)
        .formStyle(.vega)
        .animation(NookDesign.Motion.standard, value: settings.chromeGlass)
    }

    private func slider(_ title: String, _ value: Binding<Double>, in range: ClosedRange<Double> = 0...1) -> some View {
        Slider(value: value, in: range) { Text(title) }
            .labelsHidden()
            .accessibilityLabel(title)
            .frame(width: 240)
            .vegaRow(title)
    }

    #if os(macOS)
    private func spaceSection(_ space: SpaceRecord) -> some View {
        let theme = space.theme ?? SpaceTheme(accentHex: space.accentHex)
        // The first change here gives a plain space a theme, as opening the editor and moving something does.
        func change<Value>(_ path: WritableKeyPath<SpaceTheme, Value>) -> Binding<Value> {
            Binding(get: { theme[keyPath: path] }, set: { value in
                var next = theme
                next[keyPath: path] = value
                tabs.setTheme(next, forSpace: space.id)
            })
        }
        return Section("Spaces") {
            Picker("Space", selection: Binding(get: { space.id }, set: { chosen = $0 })) {
                ForEach(spaces) { Text($0.name).tag($0.id) }
            }
            .pickerStyle(.menu)
            .vegaRow("Space")
            SpaceAccentPicker(selectedHex: Binding(get: { space.accentHex }, set: {
                tabs.updateSpace(space.id, name: nil, icon: nil, accentHex: $0)
            }))
            .vegaRow("Colour")
            slider("Intensity", change(\.intensity))
            slider("Grain", change(\.grain))
            Picker("Light or dark for this space", selection: change(\.mode)) {
                Text("Auto").tag(SpaceTheme.Mode.auto)
                Text("Light").tag(SpaceTheme.Mode.light)
                Text("Dark").tag(SpaceTheme.Mode.dark)
            }
            .vegaRow("Light or dark for this space")
            LabeledContent("More colours") {
                Button("Edit theme…") { editingTheme = true }
                    .popover(isPresented: $editingTheme, arrowEdge: .trailing) {
                        SpaceThemeEditor(space: space).id(space.id)
                    }
            }
        }
    }
    #endif
}
