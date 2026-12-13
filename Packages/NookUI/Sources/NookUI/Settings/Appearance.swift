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

    public init() {}

    /// The space the Spaces section changes: the one chosen, else the front window's.
    private var space: SpaceRecord? {
        let current = tabs.activeWindowSession.flatMap { tabs.spaceID(of: $0.itemID) }
        return (chosen ?? current).flatMap { tabs.space($0) }.flatMap { $0.isAgent ? nil : $0 }
            ?? spaces.first
    }

    private var spaces: [SpaceRecord] { tabs.openSpaces.filter { !$0.isAgent } }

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
        return Form {
            #if os(macOS)
            Section {
                WindowPreview(settings: nookSettings, space: space)
                    .environment(\.colorScheme, shown)
                    .accessibilityHidden(true)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, NookDesign.Spacing.md)
            }
            #endif

            Section("Look") {
                VegaPicker("Theme", selection: $settings.appearanceMode) {
                    ForEach(AppearanceMode.allCases) { Text($0.displayName).tag($0) }
                }
                .vegaRow("Theme")
            }

            // Every other row is about the Mac window: a sidebar side, the floating URL bar, a hover
            // preview. None has a touch meaning.
            #if os(macOS)
            if let space {
                spaceSection(space)
            }

            Section("Sidebar") {
                VegaPicker("Layout", selection: $settings.sidebarIconsOnly) {
                    Text("Icons and titles").tag(false)
                    Text("Icons only").tag(true)
                }
                .vegaRow("Layout")
                VegaPicker("Side", selection: $settings.sidebarPosition) {
                    ForEach(SidebarPosition.allCases) { Text($0.displayName).tag($0) }
                }
                .vegaRow("Side")
                VegaPicker("Window buttons", selection: $settings.windowButtonStyle) {
                    ForEach(WindowButtonStyle.allCases) { Text($0.displayName).tag($0) }
                }
                .vegaRow("Window buttons")
            }

            Section("Address bar") {
                VegaPicker("Editing", selection: $settings.addressEditsInPlace) {
                    Text("Pop-up").tag(false)
                    Text("In place").tag(true)
                }
                .vegaRow("Editing")
            }

            Section("Page and previews") {
                Toggle("Address bar above the page", isOn: $settings.topBarAddressView)
                Toggle("Hide border around the page", isOn: $settings.hideWebContentBorder)
                Toggle("Preview favorites on hover", isOn: $settings.favoritePreviews)
            }

            Section("Assistant") {
                Toggle("Show the assistant", isOn: $settings.showAIAssistant)
                VegaPicker("Chat opens as", selection: $settings.aiChatFloating) {
                    Text("Sidebar").tag(false)
                    Text("Floating card").tag(true)
                }
                .vegaRow("Chat opens as")
                .disabled(!settings.showAIAssistant)
            }
            #endif
        }
        .vegaSegmented()
        .formStyle(.vega)
    }

    #if os(macOS)
    @ViewBuilder
    private func spaceSection(_ space: SpaceRecord) -> some View {
        let shownTheme = space.chromeTheme ?? SpaceTheme(points: [.center])
        // The first change here gives a plain space a theme, as opening the dialog and moving something does.
        let theme = Binding(get: { shownTheme }, set: { tabs.setTheme($0, forSpace: space.id) })
        let two = shownTheme.points.count > 1
        Section {
            VegaPicker("Space", selection: Binding(get: { space.id }, set: { chosen = $0 })) {
                ForEach(spaces) { Text($0.name).tag($0.id) }
            }
            .vegaSegmented(false)
            .vegaRow("Space")
            VegaPicker("Number of colours", selection: Binding(get: { two ? 2 : 1 }, set: { count in
                var next = shownTheme
                if count > 1 { next.addColor() } else { next.points = [next.points[0]] }
                theme.wrappedValue = next
            })) {
                Text("1").tag(1)
                Text("2").tag(2)
            }
            .vegaRow("Number of colours")
            ForEach(shownTheme.points.indices, id: \.self) { index in
                // Read by index only while it is there: a colour removed takes its row with it.
                ThemeSwatches(point: Binding(get: { theme.wrappedValue.points[min(index, theme.wrappedValue.points.count - 1)] },
                                             set: { theme.wrappedValue.points[index] = $0 }))
                    .vegaRow(two ? (index == 0 ? "First colour" : "Second colour") : "Colour")
            }
            GradientPicker(theme: theme, isDark: shown == .dark)
                .vegaRow("Gradient")
            VegaSlider("Intensity", value: theme.intensity)
                .frame(width: 240)
                .vegaRow("Intensity")
        } header: {
            Text("Space colour")
        } footer: {
            Text("To pick any colour by hand, right-click the sidebar and choose Edit Theme Color.")
        }
    }
    #endif
}
