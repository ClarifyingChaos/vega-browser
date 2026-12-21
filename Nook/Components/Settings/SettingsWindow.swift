// Licensed under GPL-3.0. See LICENSE.
//
//  SettingsWindow.swift
//  Nook
//
//  Created by Bain Gurley on 26/03/2026.
//

import SwiftUI
import NookDesign
import NookUI
import NookSettings

struct SettingsWindow: View {
    @EnvironmentObject var browserManager: BrowserManager
    @EnvironmentObject var gradientColorManager: GradientColorManager
    @Environment(\.nookSettings) var nookSettings

    private let windowSize = CGSize(width: 860, height: 600)
    @State private var query = ""

    /// The pages pushed on top of each tab's own.
    @State private var paths: [SettingsTabs: [SettingsSubPane]] = [:]

    var body: some View {
        let navigation = SettingsNavigation.shared
        let tab = navigation.currentSettingsTab
        // A sidebar pick lands on the tab's root, like System Settings.
        let selection = Binding(
            get: { navigation.currentSettingsTab },
            set: { paths[$0] = []; navigation.currentSettingsTab = $0 }
        )
        // Vega's own sidebar and page, in Vega's colours.
        HStack(spacing: 0) {
            SettingsSidebar(selection: selection, query: $query)
                .frame(width: 232)
                .background(NookDesign.Surface.side)
            SettingsDetailPane(
                tab: tab,
                path: Binding(get: { paths[tab] ?? [] }, set: { paths[tab] = $0 })
            )
            .environmentObject(browserManager)
            .environmentObject(gradientColorManager)
            // Rebuilds the pane per tab so each opens scrolled to the top.
            .id(tab)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .scrollContentBackground(.hidden)
        }
        .background(NookDesign.Surface.page)
        .ignoresSafeArea(.container, edges: .top)
        // System Settings is resizable and remembers its size; a fixed frame is not.
        .frame(minWidth: windowSize.width, minHeight: windowSize.height)
        .toggleStyle(.vega)
        .modifier(TitleBarRoom())
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .containerBackground(NookDesign.Surface.page, for: .window)
        .overlay { DialogView(inSettings: true) }
        .background(UnifiedToolbarWindow { browserManager.dialogManager.settingsWindow = $0 })
        // A dialog over a window that closes has nowhere left to be answered.
        .onDisappear { if browserManager.dialogManager.inSettings { browserManager.dialogManager.closeDialog() } }
    }

}

/// An empty item: an empty toolbar shrinks the title bar and crowds the window buttons into the corner.
private struct TitleBarRoom: ViewModifier {
    private var room: some View { Color.clear.frame(width: 1, height: 36).accessibilityHidden(true) }

    func body(content: Content) -> some View {
        // Branch at the View level: ToolbarContentBuilder's availability erasure fails to link in optimized builds.
        if #available(macOS 26, *) {
            content.toolbar { ToolbarItem(placement: .navigation) { room }.sharedBackgroundVisibility(.hidden) }
        } else {
            content.toolbar { ToolbarItem(placement: .navigation) { room } }
        }
    }
}

/// The Settings scene ignores `.windowToolbarStyle` and lays its toolbar out in the old two-row
/// preference style. System Settings' single row ( traffic
/// lights 26pt in from the corner) needs the style set on the window itself.
private struct UnifiedToolbarWindow: NSViewRepresentable {
    let found: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView { Probe(found) }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class Probe: NSView {
        private let found: (NSWindow) -> Void

        init(_ found: @escaping (NSWindow) -> Void) {
            self.found = found
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // SwiftUI installs the toolbar after the view lands, so wait one turn.
            guard let window else { return }
            found(window)
            DispatchQueue.main.async { window.toolbarStyle = .unified }
        }
    }
}

// MARK: - Sidebar

private struct SettingsSidebar: View {
    @Binding var selection: SettingsTabs
    @Binding var query: String
    @EnvironmentObject var browserManager: BrowserManager

    private var groups: [[SettingsTabs]] {
        SettingsTabs.sidebarGroups.map { group in
            group.tabs.filter { $0.matches(query) && ($0 != .extensions || browserManager.extensionManager != nil) }
        }
        .filter { !$0.isEmpty }
    }

    var body: some View {
        VStack(spacing: NookDesign.Spacing.lg) {
            TextField("Search", text: $query)
                .textFieldStyle(.vega)
            ScrollView {
                VStack(alignment: .leading, spacing: NookDesign.Spacing.lg) {
                    ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                        VStack(spacing: NookDesign.Spacing.xxs) {
                            ForEach(group, id: \.self) { row($0) }
                        }
                    }
                }
            }
            .scrollIndicators(.never)
            .focusable()
            .focusEffectDisabled()
            .onMoveCommand { direction in
                let all = groups.flatMap { $0 }
                guard let at = all.firstIndex(of: selection), direction == .up || direction == .down else { return }
                selection = all[min(max(at + (direction == .up ? -1 : 1), 0), all.count - 1)]
            }
        }
        .padding(.horizontal, NookDesign.Spacing.lg)
        .padding(.top, SettingsSubPane.top)
        .padding(.bottom, NookDesign.Spacing.lg)
    }

    private func row(_ tab: SettingsTabs) -> some View {
        let on = selection == tab
        return Button { selection = tab } label: {
            HStack(spacing: NookDesign.Spacing.lg) {
                AnimatedIcon(tab.animatedIcon, fallback: tab.icon, size: 18)
                Text(tab.name)
                Spacer(minLength: 0)
            }
            .font(NookDesign.Font.body)
            .foregroundStyle(on ? NookDesign.Surface.onChosen : Color.primary)
            .padding(.horizontal, NookDesign.Spacing.lg)
            .frame(height: NookDesign.Tab.height)
            .background { if on { NookDesign.Radius.shape(NookDesign.Tab.radius).fill(NookDesign.Surface.chosen) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Sub-Panes

/// Pages shown in place of a tab's own page.
enum SettingsSubPane: Hashable {
    /// Below the title bar, whose strip takes a click as a window drag: a button there did nothing. Level with the sidebar's search.
    static let top: CGFloat = 56

    case cookies
    case cache
    case sitePermissions
    case chromiumSites

    @MainActor @ViewBuilder
    func view(_ browserManager: BrowserManager) -> some View {
        switch self {
        case .cookies: CookieManagementView(cookieManager: browserManager.cookieManager)
        case .cache: CacheManagementView(cacheManager: browserManager.cacheManager)
        case .sitePermissions:
            VStack(alignment: .leading, spacing: 0) {
                // In line with the left edge of the page's cards.
                SettingsBackButton()
                    .padding(.leading, VegaFormStyle.pageMargin)
                    .padding(.top, SettingsSubPane.top)
                // Or the page scrolls up under the button.
                SitePermissionsView().clipped()
            }
        case .chromiumSites:
            VStack(alignment: .leading, spacing: 0) {
                SettingsBackButton()
                    .padding(.leading, VegaFormStyle.pageMargin)
                    .padding(.top, SettingsSubPane.top)
                ChromiumSitesView().clipped()
            }
        }
    }
}

extension EnvironmentValues {
    @Entry var showSettingsSubPane: (SettingsSubPane) -> Void = { _ in }
}

// MARK: - Detail Pane

private struct SettingsDetailPane: View {
    let tab: SettingsTabs
    @Binding var path: [SettingsSubPane]
    @EnvironmentObject var browserManager: BrowserManager

    var body: some View {
        NavigationStack {
            Group {
                if let pane = path.last {
                    pane.view(browserManager).environment(\.settingsBack) { path.removeLast() }
                } else {
                    tabPage
                        // FORK: room to breathe: taller rows on every page.
                        .environment(\.defaultMinListRowHeight, 40)
                        // Its first row starts below the title bar, where a click moves the window instead.
                        .contentMargins(.top, 30, for: .scrollContent)
                        .navigationTitle(tab.name)
                }
            }
            .environment(\.showSettingsSubPane) { path.append($0) }
            .onReceive(NotificationCenter.default.publisher(for: .vegaShowChromiumSites)) { _ in
                if tab == .general { path.append(.chromiumSites) }
            }
            // FORK: AppKit focuses a page's first text field, all of it selected, so the next keys
            // typed replaced a space's name. Nothing takes focus until it is clicked, as in System Settings.
            .task(id: tab) {
                try? await Task.sleep(for: .milliseconds(80))
                if let window = NSApp.windows.first(where: { $0.title == tab.name && $0.firstResponder is NSText }) {
                    window.makeFirstResponder(nil)
                }
            }
            // No bar over the page: the sidebar names it, and it starts at the window's top.
            .ignoresSafeArea(.container, edges: .top)
        }
    }

    @ViewBuilder
    private var tabPage: some View {
        switch tab {
        case .general:
            SettingsGeneralTab()
        case .appearance:
            SettingsAppearanceTab()
        case .ai:
            SettingsAITab()
        case .privacy:
            PrivacySettingsView(
                cookieManager: browserManager.cookieManager,
                cacheManager: browserManager.cacheManager
            )
        case .passwords:
            PasswordsSettingsView()
        case .adBlocker:
            SettingsAdBlockerTab()
        case .tweaks:
            SettingsTweaksTab()
        case .links:
            LinksSettingsView()
        case .spaces:
            SpacesSettingsView()
        case .shortcuts:
            ShortcutsSettingsView()
        case .extensions:
            if browserManager.extensionManager != nil {
                ExtensionSetsSettingsView()
            }
        case .updates:
            UpdatesSettingsView()
        case .developer:
            SettingsDeveloperTab()
        }
    }
}
