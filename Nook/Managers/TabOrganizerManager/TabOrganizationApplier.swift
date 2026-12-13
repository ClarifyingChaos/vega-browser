// Licensed under GPL-3.0. See LICENSE.
//
//  TabOrganizationApplier.swift
//  Nook
//
//  Maps TabOrganizationPlan actions to TabsController intents
//  and returns the Change that undoes them.
//

import Foundation
import OSLog
import NookTabsCore
import NookWeb

// MARK: - TabOrganizationApplier

/// Stateless applier that turns a ``TabOrganizationPlan`` into `TabsController` intents and
/// returns the `Change` that reverts all of them.
@MainActor
enum TabOrganizationApplier {

    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "Nook",
        category: "TabOrganizationApplier"
    )

    // MARK: - Apply

    /// Execute the plan: the groups in plan order from `after` on (nil = the top of the Tabs section), each tab
    /// named with its group, then the tabs in no group in their old `order`. Returns the change that undoes it all.
    static func apply(
        plan: TabOrganizationPlan,
        tabMapping: [Int: UUID],
        order: [Int],
        after anchor: UUID?,
        spaceID: UUID,
        tabs: TabsController
    ) -> Change {
        let before = tabs.tree
        let grouped = plan.groups.flatMap(\.tabs)
        let sequence = grouped + order.filter { !grouped.contains($0) }
        var last = anchor
        for index in sequence {
            guard let itemID = tabMapping[index] else { continue }
            tabs.move(itemID, to: .tabs(spaceID: spaceID), after: last)
            last = itemID
        }
        var names: [UUID: String?] = [:]
        for index in order { if let id = tabMapping[index] { names[id] = .some(nil) } }
        for group in plan.groups { for index in group.tabs { if let id = tabMapping[index] { names[id] = group.name } } }
        tabs.setGroupNames(names)

        for rename in plan.renames {
            guard let itemID = tabMapping[rename.tab] else { continue }
            tabs.rename(itemID, rename.name)
        }

        let duplicates = plan.duplicates.compactMap { tabMapping[$0] }
        if !duplicates.isEmpty {
            tabs.close(duplicates, archive: false)
            log.debug("Closed \(duplicates.count) duplicate tabs")
        }

        return undoChange(from: before, to: tabs.tree)
    }

    /// The change that turns `after` back into `before`: every item that differs, with its old
    /// value (nil for items the organizer created). Intents keep their own changes internal, so
    /// the organizer diffs the tree instead.
    static func undoChange(from before: TabTree, to after: TabTree) -> Change {
        var change = Change()
        for id in Set(before.items.keys).union(after.items.keys) where before.items[id] != after.items[id] {
            // updateValue keeps an explicit nil ("did not exist"); subscript assignment would drop the key.
            change.items.updateValue(before.items[id], forKey: id)
        }
        return change
    }
}
