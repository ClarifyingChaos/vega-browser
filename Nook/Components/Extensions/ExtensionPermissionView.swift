// Licensed under GPL-3.0. See LICENSE.
//
//  ExtensionPermissionView.swift
//  Nook
//
//  Created for WKWebExtension permission management
//

import SwiftUI
import NookDesign
import WebKit
import NookUI

struct ExtensionPermissionView: View {
    let extensionName: String
    let requestedPermissions: [String]
    let optionalPermissions: [String]
    let requestedHostPermissions: [String]
    let optionalHostPermissions: [String]
    var isRuntimeRequest: Bool = false
    var isUpdate: Bool = false
    var source: ExtensionSource? = nil
    var version: String = ""
    var replacing: InstalledExtension? = nil
    /// What it asks for that Vega doesn't have, said first in amber.
    var missingPermissions: [String] = []
    let onGrant: () -> Void
    let onDeny: () -> Void
    let extensionLogo: NSImage

    
    var body: some View {
        // Vega's dialog: the extension's icon by its name and where it comes from, a box of what it may do, the buttons.
        // Add stays a quiet button: Return never installs.
        VStack(alignment: .leading, spacing: NookDesign.Spacing.lg) {
            HStack(alignment: .top, spacing: NookDesign.Spacing.lg) {
                Image(nsImage: extensionLogo)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 40, height: 40)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                    Text(title)
                        .font(NookDesign.Font.title)
                        .fixedSize(horizontal: false, vertical: true)
                    if let subtitle {
                        Text(subtitle)
                            .font(NookDesign.Font.bodyRegular)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if let replacing, let source {
                switchDetails(from: replacing, to: source)
            }

            // Opens at the first row; a short list doesn't scroll. Without fixedSize the frame takes all 240 pt.
            ScrollView { box }
                .defaultScrollAnchor(.top)
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 240)
                .fixedSize(horizontal: false, vertical: true)
                // The box stays put and its rows scroll inside it, so its corners stay round.
                .background(NookDesign.Surface.lift)
                .clipShape(NookDesign.Radius.shape(NookDesign.Tab.folderRadius))

            DialogFooter(rightButtons: [
                DialogButton(text: "Cancel", variant: .secondary, keyboardShortcut: .escape, action: onDeny),
                DialogButton(text: grantTitle, variant: .primary, action: onGrant)
            ])
        }
        .frame(width: 328, alignment: .leading)
    }

    private var box: some View {
        ExtensionConsentBox(permissions: requestedPermissions, hosts: requestedHostPermissions, missing: missingPermissions)
    }

    private var subtitle: String? {
        guard let source else { return nil }
        return [source.shortName, version].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func switchDetails(from old: InstalledExtension, to new: ExtensionSource) -> some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.lg) {
            Grid(alignment: .leading, horizontalSpacing: NookDesign.Spacing.lg, verticalSpacing: NookDesign.Spacing.xs) {
                GridRow {
                    Text("Now").foregroundStyle(.secondary)
                    Text(old.source.summary(version: old.version))
                }
                GridRow {
                    Text("After").foregroundStyle(.secondary)
                    Text(new.summary(version: version))
                }
            }
            .font(NookDesign.Font.label)

            Text("\(extensionName)'s data in Vega doesn't carry over, so you may need to sign in to \(extensionName) again. The \(old.source.versionName) version is removed once the \(new.versionName) version is installed.")
                .font(NookDesign.Font.bodyRegular)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var grantTitle: String {
        if isRuntimeRequest { return "Allow" }
        if replacing != nil { return "Switch" }
        return isUpdate ? "Update" : "Add Extension"
    }

    private var title: String {
        if isRuntimeRequest { return "\(extensionName) wants more permissions" }
        if replacing != nil, let source { return "Switch \(extensionName) to the \(source.versionName) version?" }
        if isUpdate { return "The new \(extensionName) needs more permissions" }
        return "Add \(extensionName)?"
    }
}

/// What an extension may do, as rows in a box: one for its sites, one per permission. Those that reach your data
/// everywhere are marked in amber.
struct ExtensionConsentBox: View {
    let permissions: [String]
    let hosts: [String]
    var missing: [String] = []

    var body: some View {
        VStack(spacing: 0) {
            if !missing.isEmpty {
                let names = ListFormatter.localizedString(byJoining: missing.map(ExtensionCompatibility.name))
                row("exclamationmark.triangle", "\(names.prefix(1).uppercased() + names.dropFirst()) won’t work in Vega",
                    note: missing.contains(where: ExtensionCompatibility.core.contains) ? "It may not work at all" : "Everything else works", risky: true)
            }
            if permissions.isEmpty && hosts.isEmpty && missing.isEmpty {
                row("checkmark.shield", "Needs no special permissions", risky: false)
            }
            if let line = ExtensionConsentLines.hostLine(hosts) {
                row("globe", line, risky: ExtensionConsentLines.reachesEverySite(hosts))
            }
            ForEach(permissions, id: \.self) { permission in
                row(Self.symbol(of: permission), ExtensionConsentLines.description(of: permission), risky: Self.risky.contains(permission))
            }
        }
        .padding(NookDesign.Spacing.xs)
    }

    private func row(_ symbol: String, _ text: String, note: String? = nil, risky: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            NookSymbol(symbol, size: 16)
                .foregroundStyle(risky ? Color.orange : .secondary)
                .frame(width: 16, height: 18) // one column, whatever the symbol's own width
            VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                Text(text)
                    .font(NookDesign.Font.body)
                    .fixedSize(horizontal: false, vertical: true)
                if let note {
                    Text(note).font(NookDesign.Font.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, NookDesign.Spacing.sm)
        .frame(minHeight: NookDesign.Tab.height)
    }

    /// Reach into what you do or keep on other sites and apps.
    private static let risky: Set<String> = ["history", "cookies", "nativeMessaging", "clipboardRead", "webRequest",
        "declarativeNetRequest", "declarativeNetRequestWithHostAccess", "management", "debugger", "proxy", "identity", "scripting"]

    private static func symbol(of permission: String) -> String {
        switch permission {
        case "storage", "unlimitedStorage": return "internaldrive"
        case "tabs", "activeTab": return "square.on.square"
        case "bookmarks": return "bookmark"
        case "history": return "clock"
        case "cookies": return "lock"
        case "downloads": return "arrow.down.circle"
        case "notifications": return "bell"
        case "clipboardRead", "clipboardWrite": return "doc.on.clipboard"
        case "contextMenus", "menus": return "list.bullet"
        case "webRequest", "declarativeNetRequest", "declarativeNetRequestWithHostAccess": return "shield"
        case "scripting": return "chevron.left.forwardslash.chevron.right"
        default: return "puzzlepiece.extension"
        }
    }
}

/// The permission and site-access lines of the consent sheet. An import list shows the same
/// lines under each row.
struct ExtensionConsentLines: View {
    let permissions: [String]
    let hosts: [String]
    var font: SwiftUI.Font = NookDesign.Font.label
    var spacing: CGFloat = 12

    var body: some View {
        if permissions.isEmpty && hosts.isEmpty {
            Text("It does not request any special permissions.")
                .font(font)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: spacing) {
                if let hostLine {
                    Text("•  \(hostLine)")
                        .font(font)
                        .foregroundStyle(.secondary)
                }
                ForEach(permissions, id: \.self) { permission in
                    Text("•  \(Self.description(of: permission))")
                        .font(font)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var hostLine: String? { Self.hostLine(hosts) }

    static let everySite = "Read and change all your data on all websites"
    static func reachesEverySite(_ hosts: [String]) -> Bool { hostLine(hosts) == everySite }

    /// One line summarizing site access, Chrome-style.
    static func hostLine(_ hosts: [String]) -> String? {
        guard !hosts.isEmpty else { return nil }
        let names = hosts.map { pattern -> String in
            guard let range = pattern.range(of: "://") else { return pattern }
            let host = String(pattern[range.upperBound...].prefix { $0 != "/" })
            // `file:///*` has no host; the pattern itself says what it covers.
            return host.isEmpty ? pattern : host
        }
        if hosts.contains("<all_urls>") || names.contains("*") {
            return everySite
        }
        let unique = Array(Set(names)).sorted()
        let shown = unique.prefix(5).joined(separator: ", ")
        let more = unique.count > 5 ? " and \(unique.count - 5) more" : ""
        return "Read and change your data on \(shown)\(more)"
    }

    static func description(of permission: String) -> String {
        switch permission {
        case "storage":
            return "Store and retrieve data locally"
        case "activeTab":
            return "Access the currently active tab when you click the extension"
        case "tabs":
            return "Access basic information about all tabs"
        case "bookmarks":
            return "Read and modify your bookmarks"
        case "history":
            return "Access your browsing history"
        case "cookies":
            return "Access cookies for websites"
        case "webNavigation":
            return "Monitor and analyze web page navigation"
        case "scripting":
            return "Inject scripts into web pages"
        case "notifications":
            return "Display notifications"
        case "nativeMessaging":
            return "Communicate with cooperating native applications"
        case "clipboardRead":
            return "Read data you copy and paste"
        case "clipboardWrite":
            return "Modify data you copy and paste"
        case "webRequest", "declarativeNetRequest", "declarativeNetRequestWithHostAccess":
            return "Block or modify network requests"
        case "downloads":
            return "Manage your downloads"
        case "contextMenus", "menus":
            return "Add items to context menus"
        case "unlimitedStorage":
            return "Store an unlimited amount of data"
        case "management":
            return "See your other installed extensions"
        case "identity":
            return "Sign you in to web services, sometimes in the background"
        case "idle":
            return "See when you are away from your Mac"
        case "offscreen":
            return "Run a hidden page in the background"
        case "sidePanel":
            return "Open a panel of its own"
        case "alarms", "i18n", "runtime", "commands", "action":
            return "Run in the background and respond to browser events"
        default:
            return "Access \(permission) functionality"
        }
    }
}

extension ExtensionPermissionView {
    init(consent: InstallConsent, onGrant: @escaping () -> Void, onDeny: @escaping () -> Void) {
        self.init(
            extensionName: consent.name,
            requestedPermissions: consent.permissions,
            optionalPermissions: [],
            requestedHostPermissions: consent.hosts,
            optionalHostPermissions: [],
            isUpdate: consent.isUpdate,
            source: consent.source,
            version: consent.version,
            replacing: consent.replacing,
            missingPermissions: consent.missing,
            onGrant: onGrant,
            onDeny: onDeny,
            extensionLogo: consent.logo
        )
    }
}

#Preview {
    ExtensionPermissionView(
        extensionName: "Sample Extension",
        requestedPermissions: ["storage", "activeTab", "tabs"],
        optionalPermissions: ["notifications"],
        requestedHostPermissions: ["https://*.google.com/*"],
        optionalHostPermissions: ["https://github.com/*"],
        onGrant: { },
        onDeny: { },
        extensionLogo: NSImage(imageLiteralResourceName: "nook-logo-1024")
    )
}

/// After an extension is added: where to find it, and pinning it to the address bar right there.
struct ExtensionAddedView: View {
    let name: String
    let logo: NSImage
    @State var isPinned: Bool
    let onPin: (Bool) -> Void
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.lg) {
            HStack(alignment: .top, spacing: NookDesign.Spacing.lg) {
                Image(nsImage: logo)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 40, height: 40)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                    Text("\(name) is added").font(NookDesign.Font.title).fixedSize(horizontal: false, vertical: true)
                    Text("Find it in Site Controls (⇧⌘E)").font(NookDesign.Font.bodyRegular).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 10) {
                NookSymbol("pin", size: 16).foregroundStyle(.secondary)
                Text("Pin to the address bar").font(NookDesign.Font.body)
                Spacer(minLength: 0)
                Toggle("Pin to the address bar", isOn: $isPinned).labelsHidden().toggleStyle(.vega)
                    .onChange(of: isPinned) { _, on in onPin(on) }
            }
            .padding(.horizontal, 10)
            .frame(minHeight: NookDesign.Tab.height)
            .padding(NookDesign.Spacing.xs)
            .background(NookDesign.Radius.shape(NookDesign.Tab.folderRadius).fill(NookDesign.Surface.lift))
            DialogFooter(rightButtons: [DialogButton(text: "Done", variant: .primary, keyboardShortcut: .return, action: onDone)])
        }
        .frame(width: 328, alignment: .leading)
    }
}
