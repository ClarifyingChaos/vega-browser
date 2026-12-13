// Licensed under GPL-3.0. See LICENSE.
//
//  ExtensionCompatibilityCheck.swift
//  Nook
//
//  What the store page and the ask dialog say about an extension, from its manifest:
//
//    swiftc Nook/Managers/ExtensionManager/ExtensionCompatibility.swift \
//           Nook/Managers/ExtensionManager/ExtensionCompatPatcher.swift \
//           scripts/tests/ExtensionCompatibilityCheck.swift \
//           -o /tmp/extension-compatibility-check && /tmp/extension-compatibility-check
//

import Foundation

@main
struct ExtensionCompatibilityCheck {
    static func main() {
        func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL: \(what)"); exit(1) } }
        let fit = { (permissions: [String]) in ExtensionCompatibility.fit(["permissions": permissions]) }

        // WebKit's own, Vega's bridged ones and host patterns all count as there.
        check(fit(["storage", "tabs", "sidePanel", "offscreen", "<all_urls>", "https://*/*", "background"]) == .works, "supported set works")
        check(ExtensionCompatibility.fit([:]) == .works, "no permissions works")

        // Something missing that the extension can live without.
        check(fit(["storage", "history", "bookmarks"]) == .mostly(missing: ["bookmarks", "history"]), "missing extras mostly work")
        check(ExtensionCompatibility.summary(fit(["storage", "history", "bookmarks"])) == "Mostly works · no bookmarks and 1 more", "mostly summary")
        check(ExtensionCompatibility.summary(fit(["tabGroups"])) == "Mostly works · no tab groups", "camel case named")

        // What it is for, missing: only that is named.
        check(fit(["debugger", "history"]) == .wont(missing: ["debugger"]), "core missing won't work")
        check(ExtensionCompatibility.summary(fit(["debugger"])) == "Won’t work · needs Chrome’s debugger", "wont summary")
        check(ExtensionCompatibility.name("system.cpu") == "system cpu", "dotted named")

        print("extension compatibility: all checks passed")
    }
}
