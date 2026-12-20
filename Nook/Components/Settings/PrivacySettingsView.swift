// Licensed under GPL-3.0. See LICENSE.
//
//  PrivacySettingsView.swift
//  Nook
//
//  Created by Jonathan Caudill on 15/08/2025.
//

import SwiftUI
import NookUI
import WebKit

import NookDesign
import NookSettings
import NookWeb

struct PrivacySettingsView: View {
    @State private var confirmingClearHistory = false
    @State private var addingKeptSite = false
    @State private var newKeptSite = ""
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(\.nookSettings) var nookSettings
    @Environment(\.showSettingsSubPane) private var showSettingsSubPane
    @ObservedObject var cookieManager: CookieManager
    @ObservedObject var cacheManager: CacheManager
    @State private var isClearing = false

    init(cookieManager: CookieManager, cacheManager: CacheManager) {
        self.cookieManager = cookieManager
        self.cacheManager = cacheManager
    }

    var body: some View {
        @Bindable var settings = nookSettings

        Form {
            Section("Tracking") {
                scopePicker(
                    "Enhanced fingerprinting protection",
                    selection: $settings.enhancedFingerprintingProtection
                )
                scopePicker(
                    "Remove tracking from links",
                    selection: $settings.removeTrackingFromLinks
                )
                .onChange(of: nookSettings.removeTrackingFromLinks) {
                    browserManager.contentBlockerManager.prepareLinkCleaning()
                }
            }

            Section {
                // A real button, so VoiceOver and keyboard users can open it too.
                Button { showSettingsSubPane(.sitePermissions) } label: {
                    HStack {
                        Text("Site Permissions")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        NookSymbol("chevron.right", size: 16)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                HStack {
                    Text("Privacy Report")
                    Spacer()
                    Button("Show…") { browserManager.showPrivacyReport() }
                }
            }

            Section("Security") {
                settingToggle(
                    "HTTPS-Only Mode",
                    isOn: $settings.warnBeforeHTTP
                )
            }

            Section("Pop-ups") {
                settingToggle(
                    "Block pop-up ads",
                    isOn: $settings.blockScriptedPopups
                )
            }

            Section {
                settingToggle(
                    "Sites can ask to send notifications",
                    detail: "Off: every site is blocked, and none asks.",
                    isOn: $settings.sitesCanAskToNotify
                )
                settingToggle(
                    "Keep sites that notify running",
                    detail: "Their tabs never sleep, so a call still rings.",
                    isOn: $settings.keepNotifyingSitesRunning
                )
                ForEach(settings.notifyingSites, id: \.host) { site in
                    HStack {
                        Text(site.host).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        VegaSegments("Notifications from \(site.host)", selection: Binding(
                            get: { site.policy }, set: { setNotifications($0, for: site.host) })) {
                            Text("Allow").tag(SiteNotificationPolicy.allow)
                            Text("Quietly").tag(SiteNotificationPolicy.quiet)
                            Text("Block").tag(SiteNotificationPolicy.block)
                        }
                        Button { setNotifications(.ask, for: site.host) } label: {
                            NookSymbol("trash", size: 14)
                        }
                        .buttonStyle(NookIconButtonStyle(size: NookDesign.Size.iconButton, radius: NookDesign.Radius.sm))
                        .accessibilityLabel("Forget \(site.host)")
                    }
                }
            } header: {
                Text("Notifications")
            } footer: {
                Text("Vega also needs notifications turned on in System Settings › Notifications. Nothing a site sends leaves this Mac.")
            }

            Section("Network") {
                settingToggle(
                    "Hide my network address from WebRTC",
                    detail: "Some calls may fail.",
                    isOn: $settings.webRTCRelayOnly
                )
            }

            Section("History") {
                settingToggle(
                    "Search page text in history",
                    detail: "Page text stays on this Mac.",
                    isOn: $settings.searchPageTextInHistory
                )
                .onChange(of: nookSettings.searchPageTextInHistory) { _, enabled in
                    if !enabled { browserManager.historyManager.erasePageText() }
                }
            }

            Section {
                settingToggle(
                    "Clear cookies, site data and history when Vega quits",
                    detail: "Signs you out. Passwords and tabs stay.",
                    isOn: $settings.clearDataOnQuit
                )
                if settings.clearDataOnQuit {
                    // FORK: sites kept signed in when Vega clears data at quit.
                    HStack {
                        Text("Keep signed in")
                        Spacer()
                        Button("Add Site…") { newKeptSite = ""; addingKeptSite = true }
                    }
                    ForEach(settings.keepSignedInSites, id: \.self) { site in
                        HStack {
                            Text(site)
                            Spacer()
                            Button {
                                settings.keepSignedInSites.removeAll { $0 == site }
                            } label: {
                                NookSymbol("trash", size: 14)
                            }
                            .buttonStyle(NookIconButtonStyle(size: NookDesign.Size.iconButton, radius: NookDesign.Radius.sm))
                            .accessibilityLabel("Stop keeping \(site) signed in")
                        }
                    }
                }
                if !ProfileLock.shared.isLocked(browserManager.currentProfile?.id) {
                    cookiesRow
                    cacheRow
                }
                HStack {
                    Text("Browsing history")
                    Spacer()
                    Button("Clear History…") { confirmingClearHistory = true }
                }
            } header: {
                HStack(spacing: NookDesign.Spacing.md) {
                    Text("Website Data")
                    if isClearing {
                        ProgressView()
                            .controlSize(.mini)
                    }
                }
            }
        }
        .formStyle(.vega)
        .vegaDialog("Keep a Site Signed In", message: "Its cookies and data stay when Vega quits.",
                    text: $newKeptSite, placeholder: "example.com", symbol: "plus", isPresented: $addingKeptSite) {
            [VegaDialogButton("Add") {
                if let site = KeepSignedIn.normalize(newKeptSite), !nookSettings.keepSignedInSites.contains(site) {
                    nookSettings.keepSignedInSites.append(site)
                }
            }, VegaDialogButton("Cancel")]
        }
        .nookConfirm("Clear your browsing history?", message: "Every page you visited is removed from history in all spaces. You can't undo this.",
                     confirm: "Clear History", isPresented: $confirmingClearHistory, action: clearBrowsingHistory)
        .onAppear {
            Task {
                await cookieManager.loadCookies()
                await cacheManager.loadCacheData()
            }
        }
    }

    /// Open pages of the site hear the new answer at once.
    private func setNotifications(_ policy: SiteNotificationPolicy, for host: String) {
        nookSettings.setNotificationPolicy(policy, for: host)
        browserManager.tabs.sessions.filter { $0.url.host == host }.forEach { $0.notificationChoiceChanged() }
    }

    private func settingToggle(_ title: String, detail: String? = nil, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VegaLabel(title, detail)
        }
    }

    private func scopePicker(_ title: String, selection: Binding<ProtectionScope>) -> some View {
        LabeledContent {
            // Hidden copies hold the widest option's width, so the text beside it doesn't reflow.
            ZStack(alignment: .trailing) {
                ForEach(ProtectionScope.allCases) { scope in
                    scopeMenu(title, selection: .constant(scope))
                        .hidden()
                }
                scopeMenu(title, selection: selection)
            }
            .fixedSize()
        } label: {
            Text(title)
        }
    }

    private func scopeMenu(_ title: String, selection: Binding<ProtectionScope>) -> some View {
        VegaPicker(title, selection: selection) {
            ForEach(ProtectionScope.allCases) { scope in
                Text(scope.displayName).tag(scope)
            }
        }
        .labelsHidden()
    }

    // MARK: - Website Data Rows

    private var cookiesRow: some View {
        let stats = cookieManager.getCookieStats()
        return websiteDataRow(
            "Cookies",
            summary: stats.total == 0 ? "None" : "\(stats.total == 1 ? "1 cookie" : "\(stats.total.formatted()) cookies") · \(formatSize(stats.totalSize))",
            manage: .cookies
        ) {
            Button("Clear Expired Cookies") {
                clearExpiredCookies()
            }
            Button("Clear High-Risk Cookies") {
                clearHighRiskCookies()
            }
            VegaMenuDivider()
            Button("Clear All Cookies") {
                clearAllCookies()
            }
            VegaMenuDivider()
            Button("Clear All Website Data", role: .destructive) {
                clearAllWebsiteData()
            }
        }
    }

    private var cacheRow: some View {
        let sites = cacheManager.entries.count
        return websiteDataRow(
            "Cache",
            summary: sites == 0 ? "None" : sites == 1 ? "1 site" : "\(sites.formatted()) sites",
            manage: .cache
        ) {
            Button("Clear Disk Cache") {
                clearDiskCache()
            }
            Button("Clear Memory Cache") {
                clearMemoryCache()
            }
            VegaMenuDivider()
            Button("Clear Site Storage") {
                clearSiteStorage()
            }
            VegaMenuDivider()
            Button("Clear All Cache", role: .destructive) {
                clearAllCache()
            }
        }
    }

    /// System Settings' row: the name with a one-line summary, Clear at the trailing edge, and a
    /// chevron to the detail list. FORK: replaces a four-column stats grid and a 7 pt chevron.
    private func websiteDataRow<ClearItems: View>(
        _ title: String,
        summary: String,
        manage: SettingsSubPane,
        @ViewBuilder clearItems: @escaping () -> ClearItems
    ) -> some View {
        HStack(alignment: .center, spacing: NookDesign.Spacing.lg) {
            VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                // A real button, so the keyboard and VoiceOver open it too.
                Button(title) { showSettingsSubPane(manage) }.buttonStyle(.plain)
                    .accessibilityHint("Shows \(title.lowercased()) by site")
                Text(summary)
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VegaMenu("Clear", content: clearItems)
                .fixedSize()
                .disabled(isClearing)
            NookSymbol("chevron.right", size: 16)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, NookDesign.Spacing.xxs)
        .contentShape(Rectangle())
        .onTapGesture { showSettingsSubPane(manage) }
    }

    private func clearExpiredCookies() {
        isClearing = true
        Task {
            await cookieManager.deleteExpiredCookies()
            await MainActor.run {
                isClearing = false
            }
        }
    }
    
    private func clearAllCookies() {
        isClearing = true
        Task {
            await cookieManager.deleteAllCookies()
            await MainActor.run {
                isClearing = false
            }
        }
    }
    
    private func clearAllWebsiteData() {
        isClearing = true
        Task {
            await removeWebsiteData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
            await cookieManager.loadCookies()
            await cacheManager.loadCacheData()
            await MainActor.run {
                isClearing = false
            }
        }
    }
    
    private func clearBrowsingHistory() {
        browserManager.historyManager.clearHistory()
    }

    /// Tabs use one store per space; Peek and the base config have used the default.
    @MainActor
    private func removeWebsiteData(ofTypes dataTypes: Set<String>) async {
        let tabs = browserManager.tabs
        let dataStores: [WKWebsiteDataStore] = tabs.openSpaces.compactMap { tabs.profile(forSpace: $0.id)?.dataStore }
            + [WKWebsiteDataStore.default()]
        for dataStore in dataStores {
            await dataStore.removeData(ofTypes: dataTypes, modifiedSince: Date.distantPast)
        }
        // Sign-ins went: Chromium's copies go too.
        if dataTypes.contains(WKWebsiteDataTypeCookies) { await ChromiumEngine.shared.forget(sites: nil) }
    }
    
        
    // MARK: - Helper Methods
    
    // MARK: - Cache Action Methods
    
    private func clearDiskCache() {
        isClearing = true
        Task {
            await cacheManager.clear(.disk)
            await MainActor.run {
                isClearing = false
            }
        }
    }
    
    private func clearMemoryCache() {
        isClearing = true
        Task {
            await cacheManager.clear(.memory)
            await MainActor.run {
                isClearing = false
            }
        }
    }
    
    private func clearAllCache() {
        isClearing = true
        Task {
            await removeWebsiteData(ofTypes: CacheType.all)
            await cacheManager.clearAllCache()
            await MainActor.run {
                isClearing = false
            }
        }
    }
    
    // MARK: - Privacy-Compliant Actions
    
    private func clearHighRiskCookies() {
        isClearing = true
        Task {
            await cookieManager.deleteHighRiskCookies()
            await MainActor.run {
                isClearing = false
            }
        }
    }
    
    private func clearSiteStorage() {
        isClearing = true
        Task {
            await cacheManager.clearSiteStorage()
            await MainActor.run {
                isClearing = false
            }
        }
    }
    
    private func formatSize(_ bytes: Int) -> String {
        if bytes < 1024 {
            return "\(bytes) bytes"
        } else if bytes < 1024 * 1024 {
            return String(format: "%.1f KB", Double(bytes) / 1024.0)
        } else {
            return String(format: "%.1f MB", Double(bytes) / (1024.0 * 1024.0))
        }
    }
    
}

#Preview {
    PrivacySettingsView(cookieManager: CookieManager(), cacheManager: CacheManager())
        .environmentObject(BrowserManager(settings: NookSettingsService(), windowRegistry: WindowRegistry()))
}
