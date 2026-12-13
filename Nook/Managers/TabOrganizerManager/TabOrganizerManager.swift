// Licensed under GPL-3.0. See LICENSE.
//
//  TabOrganizerManager.swift
//  Nook
//
//  Public coordinator for tab organization on the system language model.
//  Tidy: sorts the loose tabs into named groups (Apple Intelligence, else by site), shortens titles, applies the plan.
//

import Foundation
import OSLog
import NookTabsCore
import NookWeb

// MARK: - TabOrganizerManager

@Observable
@MainActor
final class TabOrganizerManager {

    // MARK: - Properties

    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "Nook",
        category: "TabOrganizerManager"
    )

    /// False when Apple Intelligence is off or the Mac is not eligible; the UI hides the feature then.
    var isAvailable: Bool { TabOrganizationModel.isAvailable }

    static var maxTabs: Int { TabOrganizationModel.maxTabs }

    /// Whether an organization run is currently in progress.
    private(set) var isOrganizing: Bool = false

    /// The last error message, if any.
    private(set) var error: String?

    /// Whether a previous organization can be undone.
    private(set) var canUndo: Bool = false

    /// The change that reverts the last organization, applied with `TabsController.apply(_:)`.
    private var undoChange: Change?

    // MARK: - Tidy

    /// Tidy, as in Arc: the loose tabs of a space's Tabs section are sorted into groups, each under a named
    /// separator, long titles get short names and repeated pages close. Folders and what is in them are left alone.
    /// Apple Intelligence names the groups when it is on; without it, tabs of one site make a group.
    func organizeTabs(in spaceID: UUID, using tabs: TabsController) async {
        guard !isOrganizing else {
            Self.log.warning("Tidy already in progress, ignoring request")
            return
        }
        error = nil

        let section = tabs.children(of: .tabs(spaceID: spaceID))
        let loose = section.filter { !$0.isFolder }
        guard loose.count >= 3 else {
            error = "Tidy needs at least 3 tabs outside folders (found \(loose.count))."
            return
        }
        guard loose.count <= Self.maxTabs else {
            error = "Too many tabs (\(loose.count)). Tidy takes up to \(Self.maxTabs)."
            return
        }

        isOrganizing = true
        Self.log.info("Tidying \(loose.count) tabs")

        do {
            var mapping: [Int: UUID] = [:]
            var inputs: [TabInput] = []
            var renamable = Set<Int>()
            for (offset, item) in loose.enumerated() {
                let index = offset + 1
                let session = tabs.session(for: item.id)
                let custom = item.customTitle.flatMap { $0.isEmpty ? nil : $0 }
                let title = custom ?? session?.title ?? item.displayTitle
                guard let url = session?.url ?? item.url else { continue }
                mapping[index] = item.id
                inputs.append(TabInput(index: index, itemID: item.id, title: title, url: url))
                // A title the user typed stays; a short one needs no help.
                if custom == nil, title.count > TabOrganizationModel.cleanTitleLength { renamable.insert(index) }
            }

            let filed = section.filter(\.isFolder).flatMap { tabs.tree.subtree(of: $0.id) }
                .compactMap { id in tabs.session(for: id)?.url ?? tabs.item(id)?.url }
            let duplicates = TabOrganizationPlan.duplicates(in: inputs, filed: filed)
            let kept = inputs.filter { !duplicates.contains($0.index) }

            var groups: [TabOrganizationPlan.Group] = []
            var renames: [TabOrganizationPlan.Rename] = []
            if #available(macOS 26, *), isAvailable {
                // A second Tidy keeps the groups it made: they are offered by name, with a few of their titles.
                let named = Dictionary(grouping: loose.filter { $0.groupName != nil }, by: { $0.groupName! })
                let existing = named.map { ExistingFolder(id: UUID(), name: $0.key, sampleTitles: $0.value.prefix(5).map(\.displayTitle)) }
                // Titles run beside the grouping. They are a bonus: an error there must not cost the grouping.
                let log = Self.log
                async let titled: [TabOrganizationPlan.Rename] = {
                    do { return try await TabOrganizationModel.renames(for: kept.filter { renamable.contains($0.index) }) }
                    catch { log.error("Renames failed: \(error.localizedDescription)"); return [] }
                }()
                groups = try await TabOrganizationModel.groups(for: kept, existingFolders: existing)
                renames = await titled
            } else {
                groups = TabOrganizationPlan.bySite(kept)
            }
            try Task.checkCancellation()

            let plan = TabOrganizationPlan(groups: groups, renames: renames, duplicates: duplicates)
            let anchor = section.firstIndex { !$0.isFolder }.flatMap { $0 > 0 ? section[$0 - 1].id : nil }
            let undo = TabOrganizationApplier.apply(plan: plan, tabMapping: mapping, order: kept.map(\.index), after: anchor, spaceID: spaceID, tabs: tabs)
            undoChange = undo.isEmpty ? nil : undo
            canUndo = undoChange != nil
            lastTidied = canUndo ? kept.count : 0
            Self.log.info("Tidy applied: \(plan.groups.count) groups, \(plan.renames.count) renames, \(plan.duplicates.count) duplicates")
        } catch is CancellationError {
            // Cancellation is not a failure.
        } catch {
            self.error = error.localizedDescription
            Self.log.error("Tidy failed: \(error.localizedDescription)")
        }

        isOrganizing = false
    }

    /// How many tabs the last Tidy sorted, for its Undo toast; 0 once undone or dismissed.
    var lastTidied = 0

    // MARK: - Auto-Rename

    /// Shortens the titles of tabs that were just pinned. Skips titles the user typed and short
    /// ones, and drops a result when the tab was renamed, moved out or navigated meanwhile.
    func autoRename(_ itemIDs: [UUID], using tabs: TabsController) {
        guard #available(macOS 26, *), isAvailable else { return }
        var inputs: [TabInput] = []
        for itemID in itemIDs.prefix(Self.maxTabs) {
            guard let item = tabs.item(itemID), let url = tabs.session(for: itemID)?.url ?? item.url else { continue }
            let title = tabs.session(for: itemID)?.title ?? item.displayTitle
            guard item.customTitle?.isEmpty != false else {
                Self.log.info("Auto-rename skipped: the tab already has a custom title")
                continue
            }
            guard title.count > TabOrganizationModel.cleanTitleLength else {
                Self.log.info("Auto-rename skipped: title is \(title.count) characters, short enough")
                continue
            }
            inputs.append(TabInput(index: inputs.count + 1, itemID: itemID, title: title, url: url))
        }
        guard !inputs.isEmpty else { return }
        Task {
            do {
                for rename in try await TabOrganizationModel.renames(for: inputs) {
                    let input = inputs[rename.tab - 1]
                    guard let item = tabs.item(input.itemID), item.customTitle?.isEmpty != false,
                          case .pinned = tabs.tree.section(of: input.itemID),
                          (tabs.session(for: input.itemID)?.title ?? item.displayTitle) == input.title else { continue }
                    tabs.rename(input.itemID, rename.name)
                    Self.log.info("Auto-renamed a pinned tab")
                }
            } catch {
                Self.log.error("Auto-rename failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Undo

    /// Reverts the last organization: folders it created go away, moved and renamed tabs go back,
    /// closed duplicates return with their ids.
    func undoLastOrganization(using tabs: TabsController) {
        guard let change = undoChange else {
            Self.log.warning("undoLastOrganization called with nothing to undo")
            return
        }
        Self.log.info("Undoing last organization")
        tabs.apply(change)
        undoChange = nil
        canUndo = false
        lastTidied = 0
        Self.log.info("Undo complete")
    }
}
