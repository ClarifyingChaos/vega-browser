// Licensed under GPL-3.0. See LICENSE.
//
//  Appearance.swift
//  Nook
//
//  Created by Maciek Bagiński on 07/12/2025.
//

import NookDesign
import NookSettings
import NookWeb
import SwiftUI

public struct SettingsAppearanceTab: View {
    @Environment(NookSettingsService.self) var nookSettings
    @Environment(TabsController.self) private var tabs

    public init() {}

    /// The space the front window shows, whose colour the preview wears.
    private var accent: Color {
        let current = tabs.activeWindowSession.flatMap { tabs.spaceID(of: $0.itemID) }.flatMap { tabs.space($0) }
        return (current ?? tabs.orderedSpaces.first)?.accentColor ?? .accentColor
    }

    public var body: some View {
        VStack(spacing: 0) {
            #if os(macOS)
            // The preview stays put while the settings scroll under it.
            WindowSketch(settings: nookSettings, accent: accent)
                .frame(width: 340, height: 192)
                .accessibilityHidden(true)
                .frame(maxWidth: .infinity)
                .padding(.vertical, NookDesign.Spacing.xl)
                .background(RadialGradient(colors: [accent.opacity(0.36), .clear], center: .top, startRadius: 0, endRadius: 340))
            Divider()
            #endif
            form
        }
    }

    private var form: some View {
        @Bindable var settings = nookSettings
        return Form {
            Section("Look") {
                Picker("Theme", selection: $settings.appearanceMode) {
                    ForEach(AppearanceMode.allCases) { Text($0.displayName).tag($0) }
                }
                // Every other row is about the Mac window: a sidebar side, the floating URL bar, a hover
                // preview. None has a touch meaning.
                #if os(macOS)
                Picker(selection: $settings.sidebarWhiteCards) {
                    Text("Richer colour").tag(false)
                    Text("White cards").tag(true)
                } label: {
                    Explained("Sidebar colours", "In light and dark themes")
                }
                Picker("Material", selection: $settings.chromeGlass) {
                    Text("Standard").tag(false)
                    Text("Liquid Glass").tag(true)
                }
                if settings.chromeGlass {
                    Slider(value: $settings.glassFrost, in: 0...1) { Text("Frost") }
                    Slider(value: $settings.glassColour, in: 0...1) { Text("Space colour") }
                }
                Toggle(isOn: $settings.themeTranslucency) {
                    Explained("Translucent space themes", "Space colours let the desktop show through")
                }
                #endif
            }

            #if os(macOS)
            Section("Sidebar") {
                Picker("Layout", selection: $settings.sidebarIconsOnly) {
                    Text("Icons and titles").tag(false)
                    Text("Icons only").tag(true)
                }
                Picker("Side", selection: $settings.sidebarPosition) {
                    ForEach(SidebarPosition.allCases) { Text($0.displayName).tag($0) }
                }
                Picker(selection: $settings.windowButtonStyle) {
                    ForEach(WindowButtonStyle.allCases) { Text($0.displayName).tag($0) }
                } label: {
                    Explained("Window buttons", "Close, minimise and full screen")
                }
            }

            Section("Page and previews") {
                Toggle(isOn: $settings.topBarAddressView) { Explained("Address bar above the page", "Shows the URL bar in the web view") }
                Toggle(isOn: $settings.hideWebContentBorder) { Explained("Hide border around the page", "The page reaches the window edges") }
                Toggle(isOn: $settings.showLinkStatusBar) { Explained("Show link address on hover", "At the foot of the page") }
                Toggle(isOn: $settings.favoritePreviews) { Explained("Preview favorites on hover", "A card with the page") }
            }
            #endif
        }
        .pickerStyle(.segmented)
        .formStyle(.grouped)
        .animation(NookDesign.Motion.standard, value: settings.chromeGlass)
    }
}

/// A setting's name with what it does under it.
private struct Explained: View {
    let title: String
    let detail: String

    init(_ title: String, _ detail: String) { self.title = title; self.detail = detail }

    var body: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
            Text(title)
            Text(detail).font(NookDesign.Font.caption).foregroundStyle(.secondary)
        }
    }
}

/// The window as the choices on this page would make it.
private struct WindowSketch: View {
    let settings: NookSettingsService
    let accent: Color
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let icons = settings.sidebarIconsOnly
        let right = settings.sidebarPosition == .right
        let buttons = HStack(spacing: 3) {
            ForEach([Color.red, .yellow, .green], id: \.self) { colour in
                Circle().fill(settings.windowButtonStyle == .glass ? Color.primary.opacity(0.35) : colour)
                    .frame(width: 6, height: 6)
            }
        }
        .opacity(settings.windowButtonStyle == .onHover ? 0 : 1)
        let side = VStack(alignment: icons ? .center : .leading, spacing: 5) {
            if icons { VStack(spacing: 3) { buttons.rotationEffect(.degrees(90)).frame(width: 6, height: 24) } } else { buttons }
            ForEach(0..<4, id: \.self) { _ in
                Capsule().fill(settings.sidebarWhiteCards ? Color.white.opacity(colorScheme == .dark ? 0.2 : 0.8)
                               : accent.opacity(colorScheme == .dark ? 0.5 : 0.4)).frame(width: icons ? 12 : 74, height: 11)
            }
            Spacer(minLength: 0)
        }
        .frame(width: icons ? 26 : 92)
        .padding(7)
        let page = VStack(spacing: 0) {
            if settings.topBarAddressView { Rectangle().fill(Color.gray.opacity(0.35)).frame(height: 14) }
            Rectangle().fill(colorScheme == .dark ? Color(white: 0.1) : .white)
                .overlay(alignment: .bottomLeading) {
                    if settings.showLinkStatusBar {
                        Capsule().fill(Color.gray.opacity(0.45)).frame(width: 80, height: 8).padding(NookDesign.Spacing.sm)
                    }
                }
        }
        .clipShape(NookDesign.Radius.shape(settings.hideWebContentBorder ? 0 : NookDesign.Radius.sm))
        .padding(settings.hideWebContentBorder ? 0 : 6)
        .padding(right ? .trailing : .leading, settings.hideWebContentBorder ? 0 : -6)
        HStack(spacing: 0) {
            if right { page; side } else { side; page }
        }
        .background(
            LinearGradient(colors: [accent.opacity(settings.chromeGlass ? 0.25 + 0.6 * settings.glassColour
                                                   : settings.sidebarWhiteCards ? (colorScheme == .dark ? 0.55 : 0.5) : (colorScheme == .dark ? 0.72 : 0.64)),
                                    accent.opacity(settings.sidebarWhiteCards ? (colorScheme == .dark ? 0.1 : 0.07) : (colorScheme == .dark ? 0.28 : 0.14))],
                           startPoint: .top, endPoint: .bottom)
                .background(Color(white: colorScheme == .dark ? 0.2 : 0.96).opacity(settings.chromeGlass ? 0.55 : 1))
        )
        .clipShape(NookDesign.Radius.shape(NookDesign.Radius.lg))
        .nookElevation(.floating)
        .animation(NookDesign.Motion.standard, value: [icons, right, settings.hideWebContentBorder, settings.topBarAddressView])
    }
}
