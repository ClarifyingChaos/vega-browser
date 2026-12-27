// Licensed under GPL-3.0. See LICENSE.
//
//  Tweaks.swift
//  Nook
//
//  Created by Bain Gurley on 15/09/2026.
//

import SwiftUI
import NookDesign
import NookSettings

/// Per-site tweaks: media downloads, Facebook, Reddit, YouTube and SponsorBlock.
public struct SettingsTweaksTab: View {
    @Environment(NookSettingsService.self) var nookSettings
    @State private var newSite = ""
    @State private var showingAddSite = false

    public init() {}

    public var body: some View {
        @Bindable var settings = nookSettings
        Form {
            // Same rows as Site Search in General.
            Section {
                ForEach(settings.mediaDownloadSites, id: \.self) { site in
                    LabeledContent {
                        Button {
                            settings.mediaDownloadSites.removeAll { $0 == site }
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .foregroundStyle(NookDesign.Surface.danger)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove Site")
                    } label: {
                        Text(site)
                    }
                }

                Button {
                    showingAddSite = true
                } label: {
                    Label("Add Site", nookIcon: "plus")
                }
            } header: {
                Text("Download Button")
            }

            Section {
                Toggle("Hide Reels", isOn: $settings.facebookHideReels)
                Toggle("Hide suggested posts", isOn: $settings.facebookHideSuggested)
            } header: {
                Text("Facebook")
            }

            Section {
                Toggle("Sort feeds by Hot", isOn: $settings.redditSortHot)
            } header: {
                Text("Reddit")
            }


            YouTubeSettingsSections()
        }
        .formStyle(.vega)
        .vegaDialog("Add site", message: "For the download button", text: $newSite, placeholder: "instagram.com", symbol: "plus", isPresented: $showingAddSite) {
            [VegaDialogButton("Add", action: add), VegaDialogButton("Cancel") { newSite = "" }]
        }
    }

    private func add() {
        let domain = SiteRoutingRule.normalizeDomain(newSite)
        guard !domain.isEmpty, !nookSettings.mediaDownloadSites.contains(domain) else { return }
        nookSettings.mediaDownloadSites.append(domain)
        newSite = ""
    }
}
