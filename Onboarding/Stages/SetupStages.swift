// Licensed under GPL-3.0. See LICENSE.
//
//  SetupStages.swift
//  Nook
//
//  FORK: the setup steps after importing: your space, protection, favorites and default browser. Each holds what
//  you pick and applies it only on Continue, so Skip changes nothing.
//

import SwiftUI
import NookDesign
import NookSettings
import NookTabsCore
import NookUI
import NookWeb

/// What the setup steps hold until Continue.
struct SetupChoices {
    var spaceID: UUID?
    var name = ""
    var icon = ""
    var accentHex = ""
    var appearance = AppearanceMode.system
    var iconsOnly = false
    var glass = false
    var blockAds = true
    var blockPopups = true
    var cleanLinks = true
    var engine = SearchProvider.google.rawValue
    var favorites: Set<String> = []
}

struct SetupFavorite: Identifiable {
    let id: String
    let address: String

    static let all = [
        SetupFavorite(id: "Gmail", address: "https://mail.google.com/"),
        SetupFavorite(id: "Calendar", address: "https://calendar.google.com/"),
        SetupFavorite(id: "Drive", address: "https://drive.google.com/"),
        SetupFavorite(id: "YouTube", address: "https://www.youtube.com/"),
        SetupFavorite(id: "WhatsApp", address: "https://web.whatsapp.com/"),
        SetupFavorite(id: "Notion", address: "https://www.notion.so/"),
        SetupFavorite(id: "Figma", address: "https://www.figma.com/"),
        SetupFavorite(id: "GitHub", address: "https://github.com/"),
    ]
}

/// A step's heading, the line under it and its controls.
private struct SetupStep<Content: View>: View {
    let title: String
    let detail: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 18) {
            Text(title)
                .font(NookDesign.Font.ui(22, .semibold))
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(NookDesign.Font.ui(13))
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .frame(maxWidth: NookDesign.Size.sheetSmallWidth)
            content
        }
        .foregroundStyle(.white)
    }
}

/// The dark card the controls sit on, one row per choice.
private struct SetupCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: NookDesign.Spacing.lg) { content }
            .padding(NookDesign.Spacing.xl)
            .frame(width: 440)
            .background(Color.black.opacity(0.3), in: NookDesign.Radius.shape(NookDesign.Radius.xl))
    }
}

private struct SetupRow<Control: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: NookDesign.Spacing.lg) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(NookDesign.Font.body)
                if let detail {
                    Text(detail).font(NookDesign.Font.caption).foregroundStyle(.white.opacity(0.6))
                }
            }
            Spacer(minLength: NookDesign.Spacing.lg)
            control
        }
        .frame(minHeight: 28)
    }
}

struct SpaceStage: View {
    @Binding var choices: SetupChoices

    private static let colours = ["#6C57C9", "#14808C", "#A9476A", "#B06A2C", "#7C7C7C"]
    private static let icons = ["", "🎨", "💼", "🏠", "📚"]

    var body: some View {
        SetupStep(title: "Make your space", detail: "A name, a colour and an icon. Change any of it later.") {
            preview
            SetupCard {
                SetupRow(title: "Name") {
                    TextField("Space name", text: $choices.name)
                        .textFieldStyle(.vega)
                        .frame(width: 200)
                }
                SetupRow(title: "Colour") {
                    HStack(spacing: NookDesign.Spacing.md) {
                        ForEach(Self.colours, id: \.self) { hex in
                            Button { choices.accentHex = hex } label: {
                                NookDesign.Radius.shape(NookDesign.Radius.sm).fill(Color(hex: hex))
                                    .frame(width: 20, height: 20)
                                    .overlay(NookDesign.Radius.shape(NookDesign.Radius.sm)
                                        .strokeBorder(.white, lineWidth: choices.accentHex.uppercased() == hex ? 2 : 0))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Colour \(hex)")
                        }
                    }
                }
                SetupRow(title: "Icon") {
                    VegaPicker("Icon", selection: $choices.icon) {
                        ForEach(Self.icons, id: \.self) { Text($0.isEmpty ? "● Dot" : $0).tag($0) }
                        // An icon the space already has stays chosen.
                        if !Self.icons.contains(choices.icon) { Text(SpaceIcon.isEmoji(choices.icon) ? choices.icon : "● Dot").tag(choices.icon) }
                    }
                    .vegaSegmented().labelsHidden().fixedSize()
                }
                SetupRow(title: "Appearance") {
                    VegaPicker("Appearance", selection: $choices.appearance) {
                        ForEach(AppearanceMode.allCases) { Text($0.displayName).tag($0) }
                    }
                    .vegaSegmented().labelsHidden().fixedSize()
                }
                SetupRow(title: "Sidebar") {
                    VegaPicker("Sidebar", selection: $choices.iconsOnly) {
                        Text("Icons and titles").tag(false)
                        Text("Icons only").tag(true)
                    }
                    .vegaSegmented().labelsHidden().fixedSize()
                }
                SetupRow(title: "Chrome") {
                    VegaPicker("Chrome", selection: $choices.glass) {
                        Text("Standard").tag(false)
                        Text("Liquid Glass").tag(true)
                    }
                    .vegaSegmented().labelsHidden().fixedSize()
                }
            }
        }
    }

    private var preview: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                if !choices.iconsOnly {
                    Text(choices.name).font(NookDesign.Font.caption).lineLimit(1)
                }
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.25)).frame(height: 12)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(width: choices.iconsOnly ? 34 : 120)
            RoundedRectangle(cornerRadius: 7).fill(.white).padding([.vertical, .trailing], 5)
        }
        .frame(width: 440, height: 90)
        .background(Color(hex: choices.accentHex.isEmpty ? Self.colours[4] : choices.accentHex).opacity(choices.glass ? 0.65 : 1),
                    in: NookDesign.Radius.shape(NookDesign.Radius.lg))
        .animation(NookDesign.Motion.standard, value: choices.iconsOnly)
        .accessibilityHidden(true)
    }
}

struct PrivacyStage: View {
    @Binding var choices: SetupChoices
    var linksOnlyIncognito = false

    var body: some View {
        SetupStep(title: "Private from the start", detail: "Applied when you continue. Turn off only what you do not want.") {
            SetupCard {
                toggle("Block ads and trackers", "Vega's built-in blocker", $choices.blockAds)
                toggle("Block pop-up ads", "Windows you did not click for", $choices.blockPopups)
                toggle("Remove tracking from links",
                       linksOnlyIncognito ? "On in incognito windows only" : "Strips tracking codes from addresses", $choices.cleanLinks)
                SetupRow(title: "Search with") {
                    VegaPicker("Search with", selection: $choices.engine) {
                        ForEach(SearchProvider.allCases) { Text($0.displayName).tag($0.rawValue) }
                        // A search engine of your own stays chosen.
                        if SearchProvider(rawValue: choices.engine) == nil { Text("Your own").tag(choices.engine) }
                    }
                    .labelsHidden().fixedSize()
                }
            }
        }
    }

    private func toggle(_ title: String, _ detail: String, _ value: Binding<Bool>) -> some View {
        SetupRow(title: title, detail: detail) {
            Toggle(title, isOn: value).toggleStyle(.vega).labelsHidden()
        }
    }
}

struct FavoritesStage: View {
    @Binding var choices: SetupChoices

    var body: some View {
        SetupStep(title: "Pick your favorites", detail: "They sit at the top of the sidebar. None are chosen for you.") {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(104), spacing: NookDesign.Spacing.md), count: 4),
                      spacing: NookDesign.Spacing.md) {
                ForEach(SetupFavorite.all) { favorite in
                    let chosen = choices.favorites.contains(favorite.id)
                    Button {
                        if chosen { choices.favorites.remove(favorite.id) } else { choices.favorites.insert(favorite.id) }
                    } label: {
                        Text(favorite.id)
                            .font(NookDesign.Font.body)
                            .foregroundStyle(chosen ? Color.black : Color.white)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(chosen ? Color.white : Color.black.opacity(0.3), in: NookDesign.Radius.shape(NookDesign.Radius.lg))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
        }
    }
}

struct DefaultBrowserStage: View {
    var body: some View {
        SetupStep(title: "Open links in Vega", detail: "macOS asks you to confirm. You can change it any time in System Settings.") {
            Image("nook-logo-1024")
                .resizable()
                .scaledToFit()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)
        }
    }
}
