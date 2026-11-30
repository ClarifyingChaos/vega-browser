// Licensed under GPL-3.0. See LICENSE.
//
//  Developer.swift
//  Nook
//
//  Developer Mode and Browser Control.
//

import NookSettings
import SwiftUI
import NookUI
import NookDesign

struct SettingsDeveloperTab: View {
    @Environment(\.nookSettings) var nookSettings
    @EnvironmentObject var browserManager: BrowserManager

    var body: some View {
        @Bindable var settings = nookSettings
        Form {
            Section {
                Toggle("Developer Mode", isOn: $settings.developerModeEnabled)
                    .onChange(of: settings.developerModeEnabled) { _, on in
                        browserManager.tabs.setDeveloperMode(on)
                        DevMCPServer.shared.applyEnabledSetting(on && settings.browserControlServerEnabled)
                    }
            }

            Section {
                Toggle(isOn: $settings.browserControlServerEnabled) {
                    VegaLabel("Allow agents to control this browser", "Local apps could control your tabs.")
                }
                .disabled(!settings.developerModeEnabled)
                // The setting lives in NookSettings, which cannot reach the server; start and
                // stop it from here so the toggle still takes effect without a relaunch.
                .onChange(of: settings.browserControlServerEnabled) {
                    DevMCPServer.shared.applyEnabledSetting($1 && settings.developerModeEnabled)
                }
            } header: {
                Text("Browser Control")
            }
        }
        .formStyle(.vega)
    }
}
