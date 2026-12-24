// Licensed under GPL-3.0. See LICENSE.
//
//  HidingRules.swift
//  Nook
//
//  Fits the converted filters under the rule cap.
//

import Foundation

enum HidingRules {
    /// Blocking rules and their exceptions in list order, then the hiding rules: when the cap still cuts, only a
    /// gap where an ad was is lost. Hiding rules for the same pages become one rule with all their selectors,
    /// or thousands of single ones push Vega's own list, which is the last, over the cap.
    static func packed(_ entries: [[String: Any]], selectorsPerRule: Int = 1000) -> [[String: Any]] {
        var blocking: [[String: Any]] = [], single: [[String: Any]] = []
        var pages: [String: Int] = [:], groups: [(trigger: [String: Any], selectors: [String])] = []
        for entry in entries {
            let action = entry["action"] as? [String: Any], trigger = entry["trigger"] as? [String: Any] ?? [:]
            let type = action?["type"] as? String
            // An exception on every URL, limited by site, stays behind the hiding rules it cancels.
            if type == "ignore-previous-rules", trigger["url-filter"] as? String == ".*", trigger["resource-type"] == nil {
                single.append(entry)
                continue
            }
            guard type == "css-display-none" else { blocking.append(entry); continue }
            // One selector WebKit can't read would drop the whole rule, so only plain names are joined.
            guard let selector = action?["selector"] as? String,
                  selector.range(of: #"^[.#]?-?[A-Za-z_][A-Za-z0-9_-]*$"#, options: .regularExpression) != nil,
                  let key = try? JSONSerialization.data(withJSONObject: trigger, options: .sortedKeys).base64EncodedString()
            else { single.append(entry); continue }
            if let i = pages[key] { groups[i].selectors.append(selector) } else {
                pages[key] = groups.count
                groups.append((trigger, [selector]))
            }
        }
        let joined = groups.flatMap { group in
            stride(from: 0, to: group.selectors.count, by: selectorsPerRule).map { start -> [String: Any] in
                let selectors = group.selectors[start..<min(start + selectorsPerRule, group.selectors.count)]
                return ["trigger": group.trigger, "action": ["type": "css-display-none", "selector": selectors.joined(separator: ", ")]]
            }
        }
        return blocking + joined + single
    }
}
