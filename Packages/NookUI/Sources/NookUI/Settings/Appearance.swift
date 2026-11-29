// Licensed under GPL-3.0. See LICENSE.
//
//  Appearance.swift
//  Nook
//
//  Created by Maciek Bagiński on 07/12/2025.
//

import NookSettings
import SwiftUI

public struct SettingsAppearanceTab: View {
    @Environment(NookSettingsService.self) var nookSettings


    public init() {}

    public var body: some View {
        @Bindable var settings = nookSettings
        Form {
            SettingsHero(symbol: "paintbrush", title: "Appearance", detail: "Theme, sidebar layout and previews.")

            Section("Theme") {
                Picker("Appearance", selection: $settings.appearanceMode) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
            }

            // Every row here is about the Mac window: a sidebar side, the
            // floating URL bar, and a hover preview. None has a touch meaning.
            #if os(macOS)
            Section("Layout") {
                Picker("Sidebar Position", selection: $settings.sidebarPosition) {
                    ForEach(SidebarPosition.allCases) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }
                Toggle("Show URL bar in the web view", isOn: $settings.topBarAddressView)
            }

            Section("Material") {
                Picker("Chrome", selection: $settings.chromeGlass) {
                    Text("Standard").tag(false)
                    Text("Liquid Glass").tag(true)
                }
                .pickerStyle(.segmented)
                Slider(value: $settings.glassFrost, in: 0...1) { Text("Frost") }
                    .disabled(!settings.chromeGlass)
                Slider(value: $settings.glassColour, in: 0...1) { Text("Space colour") }
                    .disabled(!settings.chromeGlass)
            }

            Section("Window Buttons") {
                Picker("Style", selection: $settings.windowButtonStyle) {
                    ForEach(WindowButtonStyle.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section("Sidebar") {
                Picker("Show", selection: $settings.sidebarIconsOnly) {
                    Text("Icons and titles").tag(false)
                    Text("Icons only").tag(true)
                }
                .pickerStyle(.segmented)
            }

            Section("Spaces") {
                Toggle("Translucent space themes", isOn: $settings.themeTranslucency)
                Toggle("Hide border around the page", isOn: $settings.hideWebContentBorder)
            }

            Section("Previews") {
                Toggle("Show link address on hover", isOn: $settings.showLinkStatusBar)
                Toggle("Show previews when hovering favorites", isOn: $settings.favoritePreviews)
            }
            #endif
        }
        .formStyle(.grouped)
    }
}
