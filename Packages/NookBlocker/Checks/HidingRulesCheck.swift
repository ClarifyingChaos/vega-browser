// Licensed under GPL-3.0. See LICENSE.
//
//  HidingRulesCheck.swift
//  Nook
//
//  Packing hiding rules loses no selector, keeps odd ones alone and puts blocking rules first.
//
//    swiftc Packages/NookBlocker/Sources/NookBlocker/HidingRules.swift \
//           Packages/NookBlocker/Checks/HidingRulesCheck.swift -o /tmp/hiding-rules && /tmp/hiding-rules
//

import Foundation

@main
struct HidingRulesCheck {
    static func main() {
        func hide(_ selector: String, _ site: String? = nil) -> [String: Any] {
            var trigger: [String: Any] = ["url-filter": ".*"]
            if let site { trigger["if-domain"] = ["*" + site] }
            return ["trigger": trigger, "action": ["type": "css-display-none", "selector": selector]]
        }
        let block: [String: Any] = ["trigger": ["url-filter": "ads"], "action": ["type": "block"]]
        let everywhere: [String: Any] = ["trigger": ["url-filter": ".*", "if-domain": ["*a.com"]], "action": ["type": "ignore-previous-rules"]]
        let out = HidingRules.packed([
            hide(".ad"), hide("ytd-ad-slot-renderer", "youtube.com"), hide("#banner"), hide(".a > .b"), hide(".9bad"),
            everywhere, hide("#masthead-ad", "youtube.com"), hide(".top"), block,
        ], selectorsPerRule: 2)
        let got = out.map { rule in
            let action = rule["action"] as! [String: String], trigger = rule["trigger"] as! [String: Any]
            return [action["type"]!, action["selector"] ?? "", (trigger["if-domain"] as? [String])?.first ?? ""].joined(separator: "|")
        }
        precondition(got == [
            "block||",
            "css-display-none|.ad, #banner|", "css-display-none|.top|",
            "css-display-none|ytd-ad-slot-renderer, #masthead-ad|*youtube.com",
            "css-display-none|.a > .b|", "css-display-none|.9bad|", "ignore-previous-rules||*a.com",
        ], "\(got)")
        precondition(HidingRules.packed([]).isEmpty)
        print("ok")
    }
}
