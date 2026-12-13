// Licensed under GPL-3.0. See LICENSE.
//
//  ExtensionCompatibility.swift
//  Nook
//
//  Whether an extension works in Vega, read from the permissions its manifest asks for: WebKit's
//  own plus the ones `ExtensionCompatBridge` answers. Foundation only, so its check compiles it as it is.
//

import Foundation

enum ExtensionFit: Equatable {
    case works
    /// Loads and runs; what these permissions do won't happen.
    case mostly(missing: [String])
    /// Lacks what the extension is for.
    case wont(missing: [String])
}

enum ExtensionCompatibility {
    /// What WebKit implements (WKWebExtensionPermission.h, macOS 15.4).
    static let webKit: Set<String> = [
        "activeTab", "alarms", "clipboardWrite", "contextMenus", "cookies", "declarativeNetRequest",
        "declarativeNetRequestFeedback", "declarativeNetRequestWithHostAccess", "menus", "nativeMessaging",
        "scripting", "storage", "tabs", "unlimitedStorage", "webNavigation", "webRequest",
    ]
    /// Asked for by old manifests and needing nothing: Vega runs background pages anyway.
    private static let harmless: Set<String> = ["background"]
    /// Each is the whole point of the extensions that ask for it.
    // shortcut: judged by name, not by the extension's code; keep a per-extension answer if one is misjudged.
    static let core: Set<String> = [
        "debugger", "proxy", "tabCapture", "desktopCapture", "pageCapture", "vpnProvider", "ttsEngine",
        "printerProvider", "certificateProvider", "platformKeys", "documentScan", "webAuthenticationProxy",
    ]

    /// The permissions `manifest` asks for that Vega doesn't have, host patterns left out.
    static func missing(in manifest: [String: Any]) -> [String] {
        let asked = (manifest["permissions"] as? [String] ?? []).filter { !$0.contains(":") && !$0.contains("*") && $0 != "<all_urls>" }
        let have = webKit.union(ExtensionCompatPatcher.bridgedPermissions).union(harmless)
        return Set(asked).subtracting(have).sorted()
    }

    static func fit(_ manifest: [String: Any]) -> ExtensionFit {
        let missing = missing(in: manifest)
        if missing.isEmpty { return .works }
        let lacking = missing.filter(core.contains)
        return lacking.isEmpty ? .mostly(missing: missing) : .wont(missing: lacking)
    }

    /// Short words for the store page: "Mostly works · no bookmarks".
    static func summary(_ fit: ExtensionFit) -> String {
        switch fit {
        case .works: "Works in Vega"
        case .mostly(let missing): "Mostly works · no \(name(missing[0]))" + (missing.count > 1 ? " and \(missing.count - 1) more" : "")
        case .wont(let missing): "Won’t work · needs \(name(missing[0]))"
        }
    }

    /// A permission as people say it: `tabGroups` is "tab groups", `system.cpu` "system cpu".
    static func name(_ permission: String) -> String {
        if let said = said[permission] { return said }
        var words = ""
        for character in permission {
            if character == "." { words += " "; continue }
            if character.isUppercase, !words.isEmpty, words.last != " " { words += " " }
            words += character.lowercased()
        }
        return words
    }

    private static let said = ["tts": "speech", "webRequestBlocking": "request blocking", "clipboardRead": "clipboard reading", "debugger": "Chrome’s debugger"]
}
