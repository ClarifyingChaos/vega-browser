// Licensed under GPL-3.0. See LICENSE.
//
//  YouTube.swift
//  Nook
//
//  Created by Bain Gurley on 26/03/2026.
//

import NookSettings
import SwiftUI
import NookDesign
import NookTweaks

/// YouTube's sections of the Tweaks tab; the caller supplies the Form.
public struct YouTubeSettingsSections: View {
    @Environment(NookSettingsService.self) var nookSettings

    public init() {}

    public var body: some View {
        @Bindable var settings = nookSettings
        Group {
            Section {
                VegaPicker("Videos per row", selection: $settings.youTubeVideosPerRow) {
                    Text("Automatic").tag(0)
                    ForEach(YouTubeTweaks.videosPerRowRange, id: \.self) { count in
                        Text("\(count)").tag(count)
                    }
                }
                .vegaRow("Videos per row")
                Toggle("Frame thumbnails", isOn: $settings.youTubeFrameThumbnails)
                #if os(macOS)
                // There is no hover on a touch screen.
                Toggle("Disable hover previews", isOn: $settings.youTubeNoHoverPreview)
                #endif
            } header: {
                Text("YouTube")
            }

            Section("Hide on YouTube") {
                Toggle("Shorts", isOn: $settings.youTubeHideShorts)
                ForEach(YouTubeHomeSection.allCases) { section in
                    Toggle("Home: \(section.displayName)", isOn: Binding(
                        get: { nookSettings.youTubeHiddenHomeSections.contains(section.rawValue) },
                        set: { hidden in
                            nookSettings.youTubeHiddenHomeSections.removeAll { $0 == section.rawValue }
                            if hidden { nookSettings.youTubeHiddenHomeSections.append(section.rawValue) }
                        }
                    ))
                }
            }

            Section {
                Toggle(isOn: $settings.sponsorBlockEnabled) {
                    VegaLabel("Skip sponsored segments", "Uses SponsorBlock data.")
                }
            } header: {
                Text("SponsorBlock")
            }

            if nookSettings.sponsorBlockEnabled {
                Section("SponsorBlock Categories") {
                    ForEach(SponsorBlockCategory.allCases) { category in
                        LabeledContent { VegaPicker(category.displayName, selection: Binding(
                            get: {
                                SponsorBlockSkipOption(rawValue: nookSettings.sponsorBlockCategoryOptions[category.rawValue] ?? category.defaultSkipOption.rawValue) ?? category.defaultSkipOption
                            },
                            set: { newValue in
                                nookSettings.sponsorBlockCategoryOptions[category.rawValue] = newValue.rawValue
                            }
                        )) {
                            ForEach(SponsorBlockSkipOption.allCases) { option in
                                Text(option.displayName).tag(option)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                        } label: {
                            Label {
                                Text(category.displayName).vegaHelp(category.description)
                            } icon: {
                                Circle()
                                    .fill(sponsorBlockCategoryColor(category))
                                    .frame(
                                        width: NookDesign.Size.statusDot,
                                        height: NookDesign.Size.statusDot
                                    )
                            }
                        }
                    }
                }
            }
        }
    }

    private func sponsorBlockCategoryColor(_ category: SponsorBlockCategory) -> Color {
        switch category {
        case .sponsor: return .green
        case .selfpromo: return .yellow
        case .exclusive_access: return Color(red: 0, green: 0.54, blue: 0.36)
        case .interaction: return .purple
        case .intro: return .cyan
        case .outro: return .blue
        case .preview: return .teal
        case .filler: return .indigo
        case .music_offtopic: return .orange
        case .poi_highlight: return .pink
        }
    }
}
