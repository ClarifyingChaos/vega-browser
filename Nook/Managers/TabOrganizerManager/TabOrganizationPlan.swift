// Licensed under GPL-3.0. See LICENSE.
//
//  TabOrganizationPlan.swift
//  Nook
//
//  What one organizer run will do. Integers are the 1-based tab numbers from the prompt.
//

import Foundation

// MARK: - Inputs

/// A tab's prompt number, title and URL, captured before inference.
struct TabInput {
    let index: Int
    let itemID: UUID
    let title: String
    let url: URL
}

/// A folder already in the section, offered to the model so a second run files into it.
struct ExistingFolder {
    let id: UUID
    let name: String
    let sampleTitles: [String]
}

// MARK: - TabOrganizationPlan

struct TabOrganizationPlan {

    struct Group {
        let name: String
        /// Set when the model matched a group that already exists; Tidy goes by the name.
        let existingFolderID: UUID?
        let tabs: [Int]
    }

    struct Rename {
        let tab: Int
        let name: String
    }

    let groups: [Group]
    let renames: [Rename]
    /// Tabs to close because an earlier tab shows the same page.
    let duplicates: [Int]

    // MARK: - By site

    /// Tidy without Apple Intelligence: two or more tabs of one site make a group named for it, in the order
    /// each site first appears.
    /// shortcut: the name is the label before the last ("docs.google.com" is Google, "bbc.co.uk" is Co); upgrade with a public-suffix list if names look wrong.
    static func bySite(_ inputs: [TabInput]) -> [Group] {
        var order: [String] = [], tabs: [String: [Int]] = [:]
        for input in inputs {
            let labels = (input.url.host?.lowercased() ?? "").split(separator: ".")
            guard labels.count >= 2 else { continue }
            let site = String(labels[labels.count - 2])
            if tabs[site] == nil { order.append(site) }
            tabs[site, default: []].append(input.index)
        }
        return order.compactMap { site in
            guard let indices = tabs[site], indices.count >= 2 else { return nil }
            return Group(name: site.prefix(1).uppercased() + site.dropFirst(), existingFolderID: nil, tabs: indices)
        }
    }

    // MARK: - Duplicates

    /// Every tab whose page an earlier tab already shows. No model involved: two tabs are the
    /// same page when host, path, query and fragment match, ignoring scheme, "www." and a trailing slash.
    /// `filed` are the URLs of tabs already in the section's folders; a loose copy of one closes too.
    static func duplicates(in inputs: [TabInput], filed: [URL] = []) -> [Int] {
        var seen = Set(filed.map(pageKey))
        return inputs.filter { !seen.insert(pageKey($0.url)).inserted }.map(\.index)
    }

    private static func pageKey(_ url: URL) -> String {
        var host = url.host?.lowercased() ?? ""
        if host.hasPrefix("www.") { host.removeFirst(4) }
        var path = url.path
        while path.hasSuffix("/") { path.removeLast() }
        return "\(host)\(path)?\(url.query ?? "")#\(url.fragment ?? "")"
    }
}
