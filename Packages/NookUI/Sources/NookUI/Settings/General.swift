// Licensed under GPL-3.0. See LICENSE.
//
//  General.swift
//  Nook
//
//  Created by Maciek Bagiński on 07/12/2025.
//

import SwiftUI
#if os(macOS)
import AppKit
#endif
import NookDesign
import NookSettings
import NookWeb

public struct SettingsGeneralTab: View {
    @Environment(TabsController.self) private var tabs
    @Environment(NookSettingsService.self) var nookSettings
    @State private var showingAddSite = false
    @State private var showingAddEngine = false
    /// The Site Search row picked for the − button.
    @State private var selectedSite: UUID?
    /// The profile whose account and sync are shown; nil follows the window in front.
    @State private var accountProfile: UUID?

    /// The profile of the window in front, else the first one.
    private var currentProfileID: UUID? {
        tabs.windowRegistry.activeWindow.flatMap { tabs.profileID(of: $0) } ?? tabs.openProfiles.first?.id
    }

    public init() {}

    /// Set by the app: "Installed", with Chromium's version once known, or nil when Chromium is not there.
    @MainActor public static var chromiumStatus: () -> String? = { nil }
    /// Set by the app: asks and downloads Chromium if it is not there, then runs the closure.
    /// The engine setting went back to WebKit.
    @MainActor public static var leaveChromium: () -> Void = {}
    @MainActor public static var getChromium: (@escaping () -> Void) -> Void = { _ in }
    @State private var chromiumGot = false

    public var body: some View {
        @Bindable var settings = nookSettings
        Form {
            Section {
                SearchEngineList()
                Button("Add Search Engine\u{2026}", nookIcon: "plus") { showingAddEngine = true }
                Toggle(isOn: $settings.searchSuggestionsEnabled) {
                    VegaLabel("Search suggestions", "Sends typing to the engine.")
                }
            } header: {
                Text("Search")
            }

            #if os(macOS)
            // Each profile has its own Google account and sync, so these sections follow the profile picked here
            // (the window in front to begin with).
            if tabs.openProfiles.count > 1 {
                Section {
                    VegaPicker("Profile", selection: Binding(get: { accountProfile ?? currentProfileID }, set: { accountProfile = $0 })) {
                        ForEach(tabs.openProfiles) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    .vegaRow("Profile")
                }
            }
            // None with every profile locked; one picked earlier may have locked since.
            if let shown = accountProfile.flatMap({ ProfileLock.shared.isLocked($0) ? nil : $0 }) ?? currentProfileID {
                Section {
                    GoogleAccountRow(profileID: shown)
                        .id(shown)
                } header: {
                    Text("Account")
                }
                SyncSection(profileID: shown)
                    .id(shown)
            }
            #endif

            // FORK: grouped by what they are about, most-used first: search, tabs, startup, performance.
            Section {
                Toggle("Nest tabs opened from links", isOn: $settings.nestTabsFromLinks)
                #if os(macOS)
                Toggle("Keep videos playing in the sidebar", isOn: $settings.autoPictureInPicture)
                #endif
                #if os(macOS)
                Toggle("Ask before Clear Today", isOn: $settings.askBeforeClearToday)
                #endif
                VegaPicker("Archive tabs after", selection: $settings.archiveAfter) {
                    Text("12 hours").tag(12)
                    Text("24 hours").tag(24)
                    Text("7 days").tag(168)
                    Text("30 days").tag(720)
                    Text("Never").tag(0)
                }
                .vegaRow("Archive tabs after")
            } header: {
                Text("Tabs")
            }

            #if os(macOS)
            // FORK: Chromium for every site (approved mockup docs/mockups/chromium-all-sites.html). A site's own
            // choice in Site Controls still wins; Vega's own pages stay in WebKit.
            do {
                let chromium = Self.chromiumStatus()
                let sites = SitePreferences.shared.sites.values
                let exceptions = sites.filter { $0.chromium == !settings.chromiumForAllSites }.count
                Section {
                    LabeledContent {
                        VegaPicker("Load sites in", selection: Binding(
                            get: { settings.chromiumForAllSites },
                            set: { on in
                                guard on else {
                                    settings.chromiumForAllSites = false
                                    return Self.leaveChromium()
                                }
                                Self.getChromium { settings.chromiumForAllSites = true }
                            })) {
                            Text("WebKit").tag(false)
                            Text("Chromium").tag(true)
                        }
                        .labelsHidden().fixedSize()
                    } label: {
                        VegaLabel("Load sites in", "Chromium is for sites that only work in Chrome.")
                    }
                    LabeledContent("Chromium") {
                        if let chromium { Text(chromium).foregroundStyle(.secondary) }
                        else { Button("Download\u{2026}") { Self.getChromium { chromiumGot.toggle() } } }
                    }
                    .id(chromiumGot)
                    // A real button, so VoiceOver and keyboard users can open it too.
                    Button { NotificationCenter.default.post(name: .vegaShowChromiumSites, object: nil) } label: {
                        HStack {
                            Text(settings.chromiumForAllSites ? "Sites kept in WebKit" : "Sites set to Chromium")
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text("\(exceptions)").foregroundStyle(.secondary)
                            NookSymbol("chevron.right", size: 16)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                } header: {
                    Text("Web engine")
                }
            }
            #endif

            Section {
                #if os(macOS)
                OpenAtLoginToggle()
                #endif
                VegaPicker("On Startup", selection: Binding(
                    get: { nookSettings.startupLoadMode },
                    set: { nookSettings.startupLoadMode = $0 }
                )) {
                    ForEach(StartupLoadMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .vegaRow("On startup")
                #if os(macOS)
                // Quitting and Sparkle updates are both macOS-only concepts.
                Toggle("Warn before quitting Vega", isOn: $settings.askBeforeQuit)
                #endif
            } header: {
                Text("Startup")
            }

            #if os(macOS)
            DownloadsSection()

            Section {
                Button("Run Setup…") { NotificationCenter.default.post(name: .vegaRunSetup, object: nil) }
            } header: {
                Text("Setup")
            }
            #endif

            Section {
                VegaPicker("Tab Management", selection: Binding(
                    get: { nookSettings.tabManagementMode },
                    set: { nookSettings.tabManagementMode = $0 }
                )) {
                    ForEach(TabManagementMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .vegaRow("Tab management")
                Button("Unload All Inactive Tabs") {
                    tabs.unloadAllHidden()
                }
            } header: {
                Text("Performance")
            }

            // FORK: System Settings' editable list: plain rows you select, and one + / − bar under
            // them, in place of a red minus button on every row.
            Section {
                ForEach(nookSettings.siteSearchEntries) { entry in
                    HStack(spacing: NookDesign.Spacing.md) {
                        Circle()
                            .fill(entry.color)
                            .frame(width: NookDesign.Size.statusDot, height: NookDesign.Size.statusDot)
                        Text(entry.name)
                        Spacer()
                        Text(entry.domain)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 32)
                    // The row's own width and corner, 4 from the box on every side it meets.
                    .background {
                        NookDesign.Radius.shape(NookDesign.Tab.radius)
                            .fill(selectedSite == entry.id ? NookDesign.Surface.selection : .clear)
                            .padding(.horizontal, -10)
                            .padding(.vertical, -NookDesign.Spacing.xs)
                    }
                    .padding(.top, entry.id == nookSettings.siteSearchEntries.first?.id ? -NookDesign.Spacing.sm : 0)
                    .contentShape(Rectangle())
                    .onTapGesture { selectedSite = selectedSite == entry.id ? nil : entry.id }
                    .accessibilityAddTraits(selectedSite == entry.id ? [.isButton, .isSelected] : .isButton)
                }

                HStack(spacing: NookDesign.Spacing.sm) {
                    Button { showingAddSite = true } label: { Image(systemName: "plus") }
                        .vegaHelp("Add Site")
                        .accessibilityLabel("Add Site")
                    Button {
                        if let id = selectedSite {
                            nookSettings.siteSearchEntries.removeAll { $0.id == id }
                            selectedSite = nil
                        }
                    } label: { Image(systemName: "minus") }
                        .disabled(selectedSite == nil)
                        .vegaHelp("Remove Site")
                        .accessibilityLabel("Remove Site")
                    Spacer()
                    Button("Reset to Defaults") {
                        nookSettings.siteSearchEntries = SiteSearchEntry.defaultSites
                        selectedSite = nil
                    }
                }
                .buttonStyle(.vega)
            } header: {
                Text("Site Search")
            }
        }
        .formStyle(.vega)
        .vegaSheet(isPresented: $showingAddSite) {
            SiteSearchEntryEditor(entry: nil) { newEntry in
                nookSettings.siteSearchEntries.append(newEntry)
            }
        }
        .vegaSheet(isPresented: $showingAddEngine) {
            CustomSearchEngineEditor { newEngine in
                nookSettings.customSearchEngines.append(newEngine)
            }
        }
    }
}

#if os(macOS)
private extension SyncCoordinator.Status {
    var isUnavailable: Bool { if case .unavailable = self { return true } else { return false } }
}

/// FORK: spaces, favorites and pinned tabs shared between your Macs, through iCloud Drive or a Google account.
private struct SyncSection: View {
    let profileID: UUID?
    @State private var sync: SyncCoordinator

    init(profileID: UUID?) {
        self.profileID = profileID
        _sync = State(initialValue: SyncCoordinator.forProfile(profileID))
    }

    @State private var askingPassphrase = false
    /// Choosing the sync passphrase that starts sync (passwords are a separate switch).
    @State private var settingUpPassphrase = false
    @State private var changingPassphrase = false
    @State private var removing: SyncDevice?
    @State private var lockingOut: String?

    private var detail: String {
        switch sync.status {
        case .off: return "Keeps spaces, favorites, pinned tabs, open tabs, passwords and settings the same on your Macs."
        case .unavailable(let why): return why
        case .syncing: return "Syncing…"
        case .needsPassphrase: return "Paused until you choose a sync passphrase."
        case .idle(let last, let others, let waiting):
            let found = others == 0 ? "No other Mac found yet" : "\(others) other \(others == 1 ? "Mac" : "Macs")"
            return "\(found) · synced \(last.formatted(.relative(presentation: .named)))"
                + (waiting > 0 ? " · waiting for iCloud to download \(waiting) \(waiting == 1 ? "file" : "files")" : "")
        case .failed(let message): return "Couldn't sync: \(message)"
        }
    }

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { sync.isEnabled }, set: { sync.isEnabled = $0 })) {
                VegaLabel("Sync my Macs", "Encrypted with your passphrase.")
            }
            if let line = sync.removedMessage {
                Text(line).font(NookDesign.Font.secondary).foregroundStyle(.secondary)
            }
            // FORK: sync sends nothing until this Mac has the passphrase that seals it.
            if sync.isEnabled && sync.status == .needsPassphrase {
                HStack {
                    Text("Sync is paused until you choose a passphrase.")
                        .font(NookDesign.Font.secondary).foregroundStyle(.orange)
                    Spacer()
                    Button("Set Passphrase\u{2026}") { settingUpPassphrase = true }
                }
            }
            if sync.isEnabled {
                VegaPicker("Sync with", selection: Binding(get: { sync.backend }, set: { sync.backend = $0 })) {
                    ForEach(SyncCoordinator.Backend.available) { Text($0.title).tag($0) }
                }
                .vegaRow("Sync with")
                if sync.backend == .automatic && sync.status != .off {
                    Text("Syncing through \(sync.active.title).")
                        .font(NookDesign.Font.secondary).foregroundStyle(.secondary)
                    // FORK: a Mac on the fallback can't see Macs still on the server, so say why it left.
                    if sync.active != .server, let problem = sync.serverProblem {
                        Text("The Vega Sync server failed: \(problem) Your other Macs may not see this one until it works again.")
                            .font(NookDesign.Font.secondary).foregroundStyle(.orange)
                    }
                }
                if (sync.backend == .google || sync.backend == .server || sync.backend == .automatic) && !GoogleAccount.forProfile(profileID).isSignedIn {
                    if GoogleAccount.forProfile(profileID).signInExpired {
                        Text("Your Google sign-in expired. Sign in again under Account above to sync through the Vega Sync server.")
                            .font(NookDesign.Font.secondary).foregroundStyle(.orange)
                    } else {
                        Text("Sign in under Account above to sync with Google.").font(NookDesign.Font.secondary).foregroundStyle(.secondary)
                    }
                }
                Toggle("Keep open tabs the same on my Macs", isOn: Binding(get: { sync.mirrorsTabs }, set: { sync.mirrorsTabs = $0 }))
                Toggle("Also list open tabs under Spaces \u{203A} Tabs from Other Macs", isOn: Binding(get: { sync.sharesOpenTabs }, set: { sync.sharesOpenTabs = $0 }))
            }
            if sync.isEnabled {
                Toggle("Sync passwords", isOn: Binding(
                    get: { sync.passwordsEnabled },
                    // Back on with the key this Mac kept; the passphrase is asked only when that key no longer fits.
                    set: { on in
                        if on { Task { if await !sync.resumePasswords() { askingPassphrase = true } } }
                        else { sync.disablePasswords() }
                    }
                ))
                if sync.passwordsEnabled || sync.hasPassphrase {
                    LabeledContent {
                        Button("Change Passphrase\u{2026}") { changingPassphrase = true }
                    } label: {
                        VegaLabel("Passphrase", sync.passwordsEnabled ? sync.passwordStatus : nil)
                    }
                }
                if let step = sync.progress {
                    VStack(alignment: .leading, spacing: NookDesign.Spacing.xs) {
                        ProgressView(value: Double(step.step), total: Double(SyncProgress.steps))
                        Text("\(step.label)\u{2026} (\(step.step) of \(SyncProgress.steps))")
                            .font(NookDesign.Font.secondary).foregroundStyle(.secondary)
                    }
                    .animation(NookDesign.Motion.standard, value: step)
                    .accessibilityElement(children: .combine)
                }
                HStack {
                    VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                        Text(detail)
                        if sync.progress == nil, let summary = sync.summary { Text(summary) }
                    }
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(.secondary)
                    Spacer()
                    Button("Sync Now") { sync.syncNow() }
                        .disabled(sync.progress != nil || sync.status == .syncing || sync.status.isUnavailable)
                }
                if !sync.devices.isEmpty {
                    ForEach(sync.devices) { device in
                        HStack {
                            VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                                Text(device.name)
                                Text("Last synced \(device.lastSeen.formatted(.relative(presentation: .named)))")
                                    .font(NookDesign.Font.secondary).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Remove\u{2026}") { removing = device }
                        }
                    }
                    Text("Removing a Mac deletes its synced data.")
                        .font(NookDesign.Font.secondary).foregroundStyle(.secondary)
                }
                // Settings from the other Mac arrive in the background and apply at the next launch.
                if let line = sync.settingsStatus {
                    HStack {
                        Text(line).font(NookDesign.Font.secondary).foregroundStyle(.secondary)
                        Spacer()
                        Button("Restart Vega") {
                            let configuration = NSWorkspace.OpenConfiguration()
                            configuration.createsNewApplicationInstance = true
                            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
                                DispatchQueue.main.async { NSApp.terminate(nil) }
                            }
                        }
                    }
                }
            }
        } header: {
            Text("Sync")
        } footer: {
            if !sync.isEnabled { Text(detail) }
            // A Mac that has not updated is the one way this data leaves readable.
            else { Text("A Mac on an older Vega gets a readable copy of your spaces.") }
        }
        .nookConfirm("Remove \(removing?.name ?? "this Mac") from sync?",
                     message: "The next time Vega opens on it, it turns sync off and deletes the spaces, favorites, tabs, passwords, settings, history and website sign-ins it got through sync. Your other Macs keep theirs. It can join again by turning sync on.",
                     confirm: "Remove", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            if let device = removing {
                sync.removeDevice(device.id)
                // A new passphrase means a new key: the removed Mac can't open what is saved from now on.
                if sync.hasPassphrase { lockingOut = device.name }
            }
        }
        .vegaSheet(isPresented: $askingPassphrase) { SyncPassphraseSheet(sync: sync, changing: false) }
        .vegaSheet(isPresented: $settingUpPassphrase) { SyncPassphraseSheet(sync: sync, changing: false, sealOnly: true) }
        .vegaSheet(isPresented: $changingPassphrase) { SyncPassphraseSheet(sync: sync, changing: true) }
        .vegaSheet(isPresented: Binding(get: { lockingOut != nil }, set: { if !$0 { lockingOut = nil } })) {
            SyncPassphraseSheet(sync: sync, changing: true, reason: "Set a new passphrase so \(lockingOut ?? "the removed Mac") can't read what you sync from now on, even before it deletes its own copy.")
        }
    }
}

/// Sign in or out of the Google account that holds the sync files.
/// Sign in or out of the Google account Vega syncs with. Signing in turns sync on through it, so one step is enough.
public struct GoogleAccountRow: View {
    let profileID: UUID?
    @Environment(TabsController.self) private var tabs
    @State private var google: GoogleAccount
    @State private var error: String?

    public init(profileID: UUID? = nil) {
        self.profileID = profileID
        _google = State(initialValue: GoogleAccount.forProfile(profileID))
    }

    public var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                Text(google.isSignedIn ? (google.email ?? "Signed in") : "Not signed in")
                if let error {
                    Text(error).font(NookDesign.Font.secondary).foregroundStyle(NookDesign.Surface.danger)
                } else if !google.isAvailable {
                    Text("This build has no Google sign-in set up.").font(NookDesign.Font.secondary).foregroundStyle(.secondary)
                } else if google.isSigningIn {
                    Text("Finish signing in in your browser…").font(NookDesign.Font.secondary).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if google.isSignedIn {
                Button("Sign Out") { google.signOut() }
            } else if google.isSigningIn {
                Button("Cancel") { google.cancelSignIn() }
            } else {
                Button("Sign in with Google") {
                    error = nil
                    Task {
                        do {
                            try await google.signIn()
                            // The first profile on a fresh Mac takes the account's profile instead of making a second.
                            let sync = SyncCoordinator.forProfile(profileID)
                            if ProfileScope.isPrimary(profileID) { await ProfileAdoption.reconcileFirstProfile(tabs: tabs) }
                            sync.backend = .automatic
                            if sync.isEnabled { sync.syncNow() } else { sync.isEnabled = true }
                        }
                        catch { self.error = error.localizedDescription }
                    }
                }
                .disabled(!google.isAvailable)
            }
        }
    }
}

/// The sync passphrase: the first Mac creates it, every other Mac enters the same one, and any Mac can change it.
public struct SyncPassphraseSheet: View {
    let sync: SyncCoordinator
    /// Changing the passphrase of a sync that is already on, rather than turning it on.
    let changing: Bool
    /// Why it is asked, said before the usual words (a Mac was just removed).
    let reason: String?
    /// Sets only the passphrase that seals sync; passwords stay a separate switch.
    let sealOnly: Bool

    public init(sync: SyncCoordinator, changing: Bool, reason: String? = nil, sealOnly: Bool = false) {
        self.sync = sync
        self.changing = changing
        self.reason = reason
        self.sealOnly = sealOnly
    }
    @Environment(\.dismiss) private var dismiss
    @State private var passphrase = ""
    @State private var error: String?
    @State private var working = false
    @State private var copied = false
    /// Whether another Mac already chose it: nil while the sync folder is being read or when it can't be.
    @State private var exists: Bool?
    @State private var checked = false

    /// Entering the one another Mac chose, as opposed to choosing one.
    private var entering: Bool { !changing && exists == true }

    private var title: String {
        changing ? "Change Sync Passphrase" : entering ? "Enter Sync Passphrase" : exists == false ? "Create Sync Passphrase" : "Sync Passphrase"
    }

    private var footer: String {
        if changing { return (reason.map { $0 + " " } ?? "") + "Your other Macs will ask for the new passphrase. Vega can't show it again, so keep it somewhere safe, like your Passwords app." }
        if entering { return "Enter the passphrase you chose on your other Mac. On that Mac, Change Passphrase\u{2026} sets a new one if you don't have it." }
        if checked && exists == nil { return "Vega couldn't reach your sync folder to see whether another Mac has a passphrase. If one does, enter the same one here." }
        return "Enter this passphrase on your other Macs to sync with them. Vega can't show it again, so keep it somewhere safe, like your Passwords app."
    }

    public var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    HStack {
                        TextField("Passphrase", text: $passphrase)
                            .font(NookDesign.Font.bodyRegular.monospaced())
                            .onChange(of: passphrase) { copied = false }
                        if !entering {
                            Button("Suggest") { passphrase = PasswordSyncMeta.suggestedPassphrase() }
                        }
                        Button(copied ? "Copied" : "Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(passphrase, forType: .string)
                            copied = true
                        }
                        .disabled(passphrase.isEmpty)
                    }
                } header: {
                    Text(title)
                } footer: {
                    if let error { Text(error).foregroundStyle(NookDesign.Surface.danger) } else { Text(footer) }
                }
            }
            .formStyle(.vegaDialog)
            .padding(.horizontal, NookDesign.Spacing.xl)
            HStack {
                if working || (!checked && !changing) { ProgressView().controlSize(.small) }
                Button("Cancel", role: .cancel) { dismiss() }
                Button(changing ? "Change" : sealOnly ? "Set Passphrase" : "Turn On") {
                    working = true
                    Task {
                        do {
                            if changing { try await sync.changePassphrase(to: passphrase) }
                            else if sealOnly { try await sync.setUpPassphrase(passphrase) }
                            else { try await sync.enablePasswords(passphrase: passphrase) }
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                        working = false
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(passphrase.count < 8 || working)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(NookDesign.Spacing.xl)
        }
        .frame(width: 480)
        .task {
            guard !changing else { return }
            exists = await sync.passphraseExists()
            checked = true
        }
    }
}
#endif

#if os(macOS)
/// Where downloads go: a folder you choose, or a Save panel for every file (Safari's and Chrome's two settings).
private struct DownloadsSection: View {
    @AppStorage(DownloadLocation.folderKey) private var folderPath = ""
    @AppStorage(DownloadLocation.askKey) private var asksEachTime = false

    var body: some View {
        Section {
            LabeledContent("Save Downloads To") {
                HStack(spacing: NookDesign.Spacing.sm) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: folder.path))
                        .resizable()
                        .frame(width: 16, height: 16)
                    Text(FileManager.default.displayName(atPath: folder.path))
                    Button("Choose…", action: choose)
                }
            }
            .disabled(asksEachTime)
            Toggle("Ask where to save each download", isOn: $asksEachTime)
        } header: {
            Text("Downloads")
        }
    }

    private var folder: URL { _ = folderPath; return DownloadLocation.folder }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = folder
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        folderPath = url.path
    }
}
#endif

extension Notification.Name {
    /// Settings asks the app to show the setup steps again.
    public static let vegaRunSetup = Notification.Name("VegaRunSetup")
    /// Opens the list of sites whose engine differs from Settings › General › Web engine.
    public static let vegaShowChromiumSites = Notification.Name("VegaShowChromiumSites")
}
