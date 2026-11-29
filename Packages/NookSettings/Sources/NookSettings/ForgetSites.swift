// Licensed under GPL-3.0. See LICENSE.
//
//  ForgetSites.swift
//  NookSettings
//
//  FORK: which of WebKit's data records "Forget When Closed" removes.
//

public enum ForgetSites {
    /// Whether the data record named `record` (WebKit's display name, a registrable domain) goes: a marked site
    /// belongs to it, and none of `openHosts`, the hosts that still have a tab, does.
    public static func forgets(record: String, marked: [String], openHosts: [String]) -> Bool {
        let domain = record.lowercased()
        func belongs(_ host: String) -> Bool {
            let host = host.lowercased()
            return host == domain || host.hasSuffix("." + domain)
        }
        return marked.contains(where: belongs) && !openHosts.contains(where: belongs)
    }
}
