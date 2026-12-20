// Licensed under GPL-3.0. See LICENSE.
//
//  ExtensionLibraryView.swift
//  Nook
//

import AppKit
import os
import SwiftUI
import WebKit

import NookBlocker
import NookDesign
import NookSettings
import NookWeb
import NookUI

struct ExtensionLibraryView: View {
    let browserManager: BrowserManager
    let windowState: BrowserWindowState
    let settings: NookSettingsService
    let onDismiss: () -> Void
    let onShowMoreMenu: () -> Void


    private let logger = Logger(subsystem: "com.nook.browser", category: "ExtensionLibrary")

    private var currentTab: PageSession? {
        browserManager.tabs.selectedSession(in: windowState)
    }

    private var currentHost: String? {
        currentTab?.url.host
    }

    /// Only web pages can be Boosted.
    private var boostHost: String? {
        guard let url = currentTab?.url, url.scheme == "http" || url.scheme == "https" else { return nil }
        let host = Boost.normalizeHost(url.host ?? "")
        return host.isEmpty ? nil : host
    }

    @State private var moreOpen = false
    @State private var forgetDomain: String?
    /// The dot on Forget When Closed goes once it has been used.
    @AppStorage("fork.forgetSite.used") private var usedForget = false

    /// Roomy enough for a setting's name and switch, and the blocked pop-up's two buttons.
    static let width: CGFloat = 300
    private let columns = Array(repeating: GridItem(.flexible(), spacing: NookDesign.Spacing.sm), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.xl) {
            actionTiles
            blockedSection
            settingsSection
            extensionsSection
            footer
        }
        .padding(NookDesign.Spacing.xl)
        .frame(width: Self.width)
    }

    // MARK: - Actions

    /// Arc's top row: share, Boost, capture, sound.
    private var actionTiles: some View {
        HStack(spacing: NookDesign.Spacing.sm) {
            VegaMenu {
                Button("Copy Link", nookIcon: "link") {
                    guard let url = currentTab?.url.absoluteString else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url, forType: .string)
                    onDismiss()
                }
                if let url = currentTab?.url {
                    VegaShareButton(url)
                }
            } label: {
                ActionTileLabel(systemImage: "square.and.arrow.up")
            }
            .buttonStyle(ActionTileStyle(solid: true))
            .vegaHelp("Share")
            .disabled(currentTab == nil)

            Button {
                browserManager.openBoostPanel(in: windowState)
                onDismiss()
            } label: {
                ActionTileLabel(systemImage: "wand.and.sparkles")
            }
            .buttonStyle(ActionTileStyle(solid: true))
            .vegaHelp("Boost")
            .disabled(boostHost == nil)

            Button {
                onDismiss()
                browserManager.startCapture()
            } label: {
                ActionTileLabel(systemImage: "camera")
            }
            .buttonStyle(ActionTileStyle(solid: true))
            .vegaHelp("Capture")
            .disabled(currentTab == nil)

            MuteButton(tab: currentTab)
        }
    }

    // MARK: - Extensions

    private var extensionsSection: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.md) {
            Text("Extensions")
                .font(NookDesign.Font.label)
                .foregroundStyle(.secondary)
                .padding(.horizontal, NookDesign.Spacing.md)
                .padding(.top, NookDesign.Spacing.xs)

            // Chromium runs the store's copies in normal windows only (ChromiumExtensions).
            if let tab = currentTab, tab.chromium != nil, tab.isPrivate {
                Text("Extensions don’t run in private Chromium tabs.")
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, NookDesign.Spacing.md)
            }
            let extensions = browserManager.extensionManager(for: windowState)?.installedExtensions.filter { $0.isEnabled } ?? []
            LazyVGrid(columns: columns, spacing: NookDesign.Spacing.sm) {
                ForEach(extensions, id: \.id) { ext in
                    ExtensionGridItem(
                        ext: ext,
                        isPinned: settings.pinnedExtensionIDs.contains(ext.id),
                        browserManager: browserManager,
                        windowState: windowState,
                        settings: settings
                    )
                }
                Button(action: openWebStore) {
                    ActionTileLabel(systemImage: "plus", compact: true)
                }
                .buttonStyle(ActionTileStyle())
                .vegaHelp("Add Extension…")
            }
        }
        // The same box as the settings above it: its tiles' corners share its centre.
        .padding(NookDesign.Spacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NookDesign.Surface.lift, in: NookDesign.Radius.shape(NookDesign.Tab.folderRadius))
    }

    // MARK: - Settings

    @State private var contentBlockerEnabled: Bool = true

    /// First while there is one: which address was refused, and what to do about it.
    @ViewBuilder
    private var blockedSection: some View {
        if currentHost != nil, let tab = currentTab, let blocked = tab.blockedPopup {
            VStack(spacing: NookDesign.Spacing.lg) {
                VStack(spacing: NookDesign.Spacing.xxs) {
                    Text("Pop-up blocked").font(NookDesign.Font.label)
                    Text(blocked.host ?? blocked.absoluteString)
                        .font(NookDesign.Font.secondary).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                        .vegaHelp(blocked.absoluteString)
                }
                PopupChoiceButtons(session: tab, done: onDismiss)
            }
            .padding(NookDesign.Spacing.lg)
            .frame(maxWidth: .infinity)
            .background(NookDesign.Surface.lift, in: NookDesign.Radius.shape(NookDesign.Tab.radius))
        }
    }

    /// One line per setting. The privacy switches show at once; the rest sit under More, and one changed for this site
    /// stays in view.
    private var settingsSection: some View {
        PanelBox {
            if let host = currentHost {
                SiteToggleRow(title: "Content Blocker", isOn: contentBlockerEnabled) {
                    contentBlockerEnabled.toggle()
                    browserManager.contentBlockerManager.allowDomain(host, allowed: !contentBlockerEnabled)
                }
                .onAppear { contentBlockerEnabled = !browserManager.contentBlockerManager.isDomainAllowed(host) }
                .onChange(of: currentHost) { _, newHost in
                    if let newHost { contentBlockerEnabled = !browserManager.contentBlockerManager.isDomainAllowed(newHost) }
                }

                if let tab = currentTab, tab.enhancedFingerprintingProtectionApplies {
                    SiteToggleRow(title: "Fingerprint Guard", isOn: tab.usesEnhancedFingerprintingProtection) {
                        if tab.usesEnhancedFingerprintingProtection {
                            tab.reloadWithoutEnhancedFingerprintingProtection()
                        } else {
                            tab.reloadWithEnhancedFingerprintingProtection()
                        }
                    }
                    if !tab.usesEnhancedFingerprintingProtection { note("Standard until you leave this site") }
                }

                let site = SitePreferences.shared.prefs(for: host)
                // An incognito window keeps nothing anyway.
                if !windowState.isIncognito {
                    let forgets = site.forgetOnClose == true
                    SiteToggleRow(title: "Forget When Closed", isOn: forgets, isNew: !usedForget) {
                        usedForget = true
                        SitePreferences.shared.update(host) { $0.forgetOnClose = forgets ? nil : true }
                    }
                    if forgets {
                        note("Signs you out of \(forgetDomain ?? SitePreferences.key(for: host) ?? host)")
                            // The whole domain goes, so name it, not the page's own host.
                            .task(id: host) {
                                forgetDomain = nil
                                if let store = currentTab.flatMap({ browserManager.tabs.profile(for: $0)?.dataStore }) {
                                    forgetDomain = await CacheManager.siteDataDomain(host: host, in: store)
                                }
                            }
                    }
                }

                // Chromium instead of WebKit for this site (docs/CHROMIUM-PLAN.md); a private window follows it, but does not change it.
                // A site's own choice, else Settings › General › Web engine; stored only where it differs from that.
                let allSites = browserManager.nookSettings?.chromiumForAllSites == true
                let chromium = site.chromium ?? allSites
                if !windowState.isIncognito, moreOpen || chromium {
                    let ready = ChromiumEngine.shared.isAvailable
                    SiteToggleRow(title: "Chromium", isOn: chromium && ready) {
                        let on = !(chromium && ready), tab = currentTab
                        let apply = {
                            SitePreferences.shared.update(host) { $0.chromium = on == allSites ? nil : on }
                            if on { tab?.refresh() } else { tab?.leaveChromium() }
                        }
                        if on { ChromiumDownload.shared.get(over: windowState.window, then: apply) } else { apply() }
                    }
                    note(!ready ? "Load in Chromium. Downloads it first." : chromium ? "Loads in Chromium, signed in as in WebKit." : "Load in Chromium")
                }

                // FORK: per-site settings that WebKit applies on the next load (see SitePreferences).
                if moreOpen || site.javaScript == false {
                    SiteToggleRow(title: "JavaScript", isOn: site.javaScript != false) {
                        SitePreferences.shared.update(host) { $0.javaScript = $0.javaScript == false ? nil : false }
                        currentTab?.refresh()
                    }
                }
                if moreOpen || site.mobileSite == true {
                    SiteToggleRow(title: "Mobile Site", isOn: site.mobileSite == true) {
                        SitePreferences.shared.update(host) { $0.mobileSite = $0.mobileSite == true ? nil : true }
                        currentTab?.refresh()
                    }
                }
                let popupsAllowed = site.allowsPopups ?? !settings.blockScriptedPopups
                if currentTab?.blockedPopup == nil, moreOpen || popupsAllowed == settings.blockScriptedPopups {
                    SiteToggleRow(title: "Pop-ups", isOn: popupsAllowed) {
                        SitePreferences.shared.update(host) { $0.allowsPopups = !popupsAllowed }
                        currentTab?.popupChoiceChanged()
                    }
                }
                // A site's notifications, on secure pages of normal windows: the only ones that may send any.
                if let tab = currentTab, tab.url.scheme == "https", !windowState.isIncognito {
                    // Stacked: the panel is too narrow for the label and three choices on one line.
                    VStack(alignment: .leading, spacing: NookDesign.Spacing.xs) {
                        SiteRowLabel(title: "Notifications")
                        VegaSegments("Notifications", selection: Binding(
                            get: { settings.notificationPolicy(for: host) },  // Not yet asked: none chosen.
                            set: { settings.setNotificationPolicy($0, for: host); tab.notificationChoiceChanged() }), fills: true) {
                            Text("Allow").tag(SiteNotificationPolicy.allow)
                            Text("Quietly").tag(SiteNotificationPolicy.quiet)
                            Text("Block").tag(SiteNotificationPolicy.block)
                        }
                        .font(NookDesign.Font.secondary)
                    }
                    .padding(.horizontal, NookDesign.Spacing.md)
                    .padding(.vertical, NookDesign.Spacing.sm)
                }
                let developer = settings.isDeveloperSite(host)
                if moreOpen || developer {
                    SiteToggleRow(title: "Developer Mode", isOn: developer) {
                        withAnimation(NookDesign.Motion.spring) { settings.setDeveloperSite(host, on: !developer) }
                    }
                }
            }

            // FORK: per site when there is one; the global setting only without a page.
            let pipHost = currentHost
            let pipChoice = SitePreferences.shared.prefs(for: pipHost).autoPiP
            let pipOn = pipChoice ?? settings.autoPictureInPicture
            if pipHost == nil || moreOpen || pipOn != settings.autoPictureInPicture {
                SiteToggleRow(title: "Picture-in-Picture", isOn: pipOn) {
                    if let pipHost { SitePreferences.shared.update(pipHost) { $0.autoPiP = !pipOn } }
                    else { settings.autoPictureInPicture.toggle() }
                }
            }

            if currentHost != nil {
                Button {
                    withAnimation(NookDesign.Motion.quick) { moreOpen.toggle() }
                } label: {
                    // Inside the label, so the whole row is the button.
                    HStack {
                        SiteRowLabel(title: moreOpen ? "Less" : "More")
                        Image(systemName: moreOpen ? "chevron.up" : "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                        .modifier(SiteRowSurface())
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// A line under a row, for what the switch alone does not say.
    private func note(_ text: String) -> some View {
        Text(text)
            .font(NookDesign.Font.secondary)
            .foregroundStyle(.secondary)
            .padding(.horizontal, NookDesign.Spacing.md)
            .padding(.vertical, NookDesign.Spacing.xs)
    }

    // MARK: - Footer

    private var footer: some View {
        let secure = currentTab?.url.scheme == "https"
        return HStack {
            Label(secure ? "Secure" : "Not Secure", systemImage: secure ? "lock.fill" : "lock.open.fill")
                .font(NookDesign.Font.body)
                .padding(.horizontal, NookDesign.Spacing.md)
                .frame(height: NookDesign.Size.row)
                .background(NookDesign.Surface.field, in: NookDesign.Radius.shape(NookDesign.Tab.radius))
                .vegaHelp(currentHost ?? "")

            Spacer()

            VegaMenu {
                Button("Clear Cache") { clear(cache: true) }
                    .disabled(currentHost == nil)
                Button("Clear Cookies") { clear(cache: false) }
                    .disabled(currentHost == nil)
                VegaMenuDivider()
                Button("Manage Boosts…") {
                    browserManager.openSettings(tab: .tweaks)
                    onDismiss()
                }
                Button("New Boost…") {
                    browserManager.openBoostPanel(in: windowState)
                    onDismiss()
                }
                .disabled(boostHost == nil)
                VegaMenuDivider()
                Button("Manage Extensions…") {
                    browserManager.openSettings(tab: .extensions)
                    onDismiss()
                }
                Button("Add Extension…", action: openWebStore)
                VegaMenuDivider()
                Button("All Site Settings…", action: onShowMoreMenu)
            } label: {
                NookSymbol("ellipsis", size: 18)
                    .font(.system(size: NookDesign.Size.spaceIcon, weight: .semibold))
                    .frame(width: NookDesign.Size.iconButton + NookDesign.Spacing.xs,
                           height: NookDesign.Size.iconButton + NookDesign.Spacing.xs)
                    .background(NookDesign.Surface.lift, in: NookDesign.Radius.shape(NookDesign.Tab.radius))
                    .contentShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
            }
            .buttonStyle(.plain)
            .fixedSize()
            .vegaHelp("More")
        }
    }

    /// Extensions come from the Chrome Web Store, whose pages get Nook's install button.
    private func openWebStore() {
        browserManager.tabs.open(url: ExtensionStore.chromeWebStoreURL, in: windowState, placement: .newTab)
        onDismiss()
    }

    private func clear(cache: Bool) {
        guard let host = currentHost else { return }
        Task {
            if cache {
                await browserManager.cacheManager.clearCache(host: host)
            } else {
                await browserManager.cookieManager.deleteCookies(sentTo: host)
            }
        }
        onDismiss()
    }
}

// MARK: - Tiles

/// A square action tile, pressing in a touch.
private struct ActionTileStyle: ButtonStyle {
    /// Outside a box, so a box's colour itself.
    var solid = false
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isEnabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
            .background {
                NookDesign.Radius.shape(NookDesign.Tab.radius)
                    .fill(solid ? NookDesign.Surface.lift : NookDesign.Surface.bright)
                    .overlay { NookDesign.Radius.shape(NookDesign.Tab.radius).fill(Color.primary.opacity(configuration.isPressed ? 0.10 : isHovering && isEnabled ? 0.08 : 0)) }
            }
            .contentShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(NookDesign.Motion.quick, value: configuration.isPressed)
            .animation(NookDesign.Motion.hover(isHovering), value: isHovering)
            .onHoverTracking { isHovering = $0 }
    }
}

private struct ActionTileLabel: View {
    let systemImage: String
    var compact = false

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: compact ? NookDesign.Size.spaceIcon : NookDesign.Size.spaceIcon + 4, weight: .regular))
            .contentTransition(.symbolEffect(.replace))
            .frame(maxWidth: .infinity)
            .frame(height: 40) // FORK: between Arc's compact key (34) and Nook's 44, for room round the icon
    }
}

// MARK: - Mute Button (reactive to tab state)

private struct MuteButton: View {
    let tab: PageSession?

    var body: some View {
        let muted = tab?.isAudioMuted ?? false
        Button {
            tab?.toggleMute()
        } label: {
            ActionTileLabel(systemImage: muted ? "speaker.slash" : "speaker.wave.2")
        }
        .buttonStyle(ActionTileStyle(solid: true))
        .vegaHelp(muted ? "Unmute" : "Mute")
        .disabled(tab == nil)
    }
}

// MARK: - Extension Grid Item

private struct ExtensionGridItem: View {
    let ext: InstalledExtension
    let isPinned: Bool
    let browserManager: BrowserManager
    let windowState: BrowserWindowState
    let settings: NookSettingsService

    @State private var isHovering = false
    @State private var badgeText: String?

    private var currentTab: PageSession? {
        browserManager.tabs.selectedSession(in: windowState)
    }

    var body: some View {
        Button {
            triggerExtensionAction()
        } label: {
            Group {
                if let iconPath = ext.iconPath, let nsImage = NSImage(contentsOfFile: iconPath) {
                    Image(nsImage: nsImage)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: NookDesign.Size.essentialsFavicon + 2, height: NookDesign.Size.essentialsFavicon + 2)
                } else {
                    NookSymbol("puzzlepiece.extension", size: 19)
                        .font(NookDesign.Font.title)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: NookDesign.Size.essentialsTile)
            .overlay(alignment: .topTrailing) {
                if let badge = badgeText, !badge.isEmpty {
                    Text(badge)
                        .font(NookDesign.Font.micro)
                        .foregroundStyle(.white)
                        .padding(.horizontal, NookDesign.Spacing.xs)
                        .padding(.vertical, 1)
                        .background(Color.red, in: NookDesign.Radius.shape(NookDesign.Radius.xs))
                        .padding(NookDesign.Spacing.xs)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isPinned {
                    Image(systemName: "pin.fill")
                        .font(NookDesign.Font.micro)
                        .foregroundStyle(.secondary)
                        .padding(NookDesign.Spacing.xs)
                }
            }
        }
        .buttonStyle(ActionTileStyle())
        .vegaHelp(ext.name)
        .onHoverTracking { isHovering = $0 }
        .onAppear { refreshBadge() }
        .extensionContextMenu(for: ext, browserManager: browserManager)
        .accessibilityLabel(ext.name)
        .accessibilityHint("Extension. Double-tap to activate.")
        .accessibilityAddTraits(.isButton)
    }

    private func triggerExtensionAction() {
        guard let ctx = ExtensionSetRegistry.shared.manager(for: windowState).getExtensionContext(for: ext.id) else { return }

        if ctx.webExtension.hasBackgroundContent {
            ctx.loadBackgroundContent { error in
                if let error { Logger(subsystem: "com.nook.browser", category: "ExtensionLibrary").error("Background wake failed: \(error.localizedDescription, privacy: .public)") }
            }
        }

        let adapter = ExtensionSetRegistry.shared.manager(for: windowState).actionAdapter(in: windowState)
        ExtensionSetRegistry.shared.manager(for: windowState).performAction(ctx, for: adapter)
    }

    private func refreshBadge() {
        guard let ctx = ExtensionSetRegistry.shared.manager(for: windowState).getExtensionContext(for: ext.id) else {
            badgeText = nil
            return
        }
        let adapter = ExtensionSetRegistry.shared.manager(for: windowState).actionAdapter(in: windowState)
        badgeText = ctx.action(for: adapter)?.badgeText
    }
}

// MARK: - Rows

/// Rows in one rounded box, drawn as in Vega's menus: no lines, and the row under the pointer filled. The box is a
/// folder's, 4 pt around its rows, so their corners share a centre.
private struct PanelBox<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(NookDesign.Spacing.xs)
        .background(NookDesign.Surface.lift, in: NookDesign.Radius.shape(NookDesign.Tab.folderRadius))
    }
}

/// A compact row's icon and name.
private struct SiteRowLabel: View {
    let title: String
    var isNew = false

    var body: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            HStack(spacing: NookDesign.Spacing.xs) {
                Text(title)
                    .font(NookDesign.Font.body)
                    .lineLimit(1)
                if isNew {
                    Circle().fill(Color.green).frame(width: 6, height: 6).accessibilityLabel("New")
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// The height and hover fill of a compact row; the whole of it answers the pointer.
private struct SiteRowSurface: ViewModifier {
    @State private var isHovering = false
    @Environment(\.self) private var environment

    func body(content: Content) -> some View {
        content
            // On the filled row a switch in the same colour would vanish.
            .tint(NookDesign.Surface.accent)
            .padding(.horizontal, NookDesign.Spacing.md)
            .frame(height: NookDesign.Size.row)
            .background(isHovering ? environment.vegaPanelSelection : .clear,
                        in: NookDesign.Radius.shape(NookDesign.Tab.radius))
            .contentShape(Rectangle())
            .onHoverTracking { isHovering = $0 }
    }
}

/// One setting on one line, with a small switch. A click anywhere on the row flips it.
private struct SiteToggleRow: View {
    let title: String
    let isOn: Bool
    var isNew = false
    let action: () -> Void

    var body: some View {
        HStack(spacing: NookDesign.Spacing.xs) {
            SiteRowLabel(title: title, isNew: isNew)
            // Its hidden label names it to VoiceOver.
            Toggle(title, isOn: Binding(get: { isOn }, set: { _ in action() }))
                .toggleStyle(.vega)
                .controlSize(.small)
                .labelsHidden()
        }
        .modifier(SiteRowSurface())
        .onTapGesture(perform: action)
    }
}
