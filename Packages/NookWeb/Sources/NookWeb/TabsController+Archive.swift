// Licensed under GPL-3.0. See LICENSE.
//
//  The Archive: tabs closed out of a tabs section, and tabs nobody opened for a while.
//

import Foundation
import NookTabsCore

extension TabsController {
    func saveArchive() {
        store.save(archive)
    }

    /// Files a closed tabs-section subtree. Private windows, the Agent space and read-only runs keep nothing.
    func archiveClosed(_ closed: ClosedEntry, reason: ArchiveReason) {
        guard !isReadOnly, closed.section.spaceID != agentSpaceID,
              let entry = ArchiveEntry(closed: closed, reason: reason) else { return }
        archive.add(entry)
        saveArchive()
    }

    /// Merges imported entries into the Archive and saves once. Returns how many are still in the Archive after trimming.
    public func importArchive(_ entries: [ArchiveEntry]) -> Int {
        guard !isReadOnly, !entries.isEmpty else { return 0 }
        let ids = Set(entries.map(\.id))
        archive.merge(entries, now: Date())
        saveArchive()
        return archive.entries.filter { ids.contains($0.id) }.count
    }

    /// Removes entries holding any of `ids` (items that are back in the tree).
    func dropArchived(containing ids: Set<UUID>) {
        if archive.remove(containing: ids) { saveArchive() }
    }

    public func removeFromArchive(_ id: UUID) {
        dropArchived(containing: [id])
    }

    /// Puts an entry back at the top of its space's tabs section (this window's space when that
    /// one is gone) and selects it.
    public func restoreArchived(_ id: UUID, in window: BrowserWindowState) {
        guard window.privateTree == nil, let entry = archive.entries.first(where: { $0.id == id }),
              let spaceID = tree.space(entry.spaceID)?.id ?? fallbackSpaceID(for: window),
              perform(.main, "restoreArchived", { try $0.restore(entry.items, toTopOf: spaceID) }) != nil else { return }
        restoreGuard(entry.guarded)
        dropArchived(containing: Set(entry.items.map(\.id)))
        dropClosed(containing: Set(entry.items.map(\.id)))
        for host in entry.items where host.isFolder || entry.items.contains(where: { $0.parent == .folder(itemID: host.id) }) {
            openFolder(host.id)
        }
        if let first = entry.items.first(where: { !$0.isFolder }) { select(first.id, in: window) }
    }

    private func fallbackSpaceID(for window: BrowserWindowState) -> UUID? {
        if let id = window.spaceID, let space = tree.space(id), !space.isAgent { return id }
        return tree.orderedSpaces.first { !$0.isAgent }?.id
    }

    /// Moves top-level tabs idle past Settings > General > Archive tabs after into the Archive.
    /// Runs at launch, on activation and on window attach; no timer.
    public func archiveIdleTabs(now: Date = Date()) {
        let hours = settings.archiveAfter
        guard hours > 0, !isReadOnly else { return }
        let before = device.lastActive
        let shielded = archiveProtectedIDs()
        for id in archiveShielded.subtracting(shielded) where tree.item(id) != nil { device.stampActive(id, at: now) }
        archiveShielded = shielded
        let roots = device.idleArchiveRoots(in: tree, olderThan: TimeInterval(hours) * 3600, keeping: shielded, now: now)
        if device.lastActive != before { save() }
        for root in roots { remove(root, promotingChildren: false, archiving: .auto) }
    }

    public func keepsAwake(_ id: UUID) -> Bool { device.keepAwake?.contains(id) == true }

    /// Never put to sleep: marked Keep Loaded, or a site allowed to notify while "Keep sites that notify running" is
    /// on, so its call still rings.
    public func staysLoaded(_ id: UUID) -> Bool { keepsAwake(id) || notifies(id) }

    private func notifies(_ id: UUID) -> Bool {
        guard settings.keepNotifyingSitesRunning, let host = (session(for: id)?.url ?? item(id)?.url)?.host else { return false }
        return [.allow, .quiet].contains(settings.notificationPolicy(for: host))
    }

    /// The items that load at launch: Keep Loaded, and sites allowed to notify.
    public var keptItemIDs: [UUID] {
        Array((device.keepAwake ?? []).union(tree.items.keys.filter { !(item($0)?.isFolder ?? true) && notifies($0) }))
    }

    /// Tabs, pinned tabs and favorites; private tabs are not in `tree`.
    public func canKeepAwake(_ id: UUID) -> Bool {
        guard let item = tree.item(id), !item.isFolder else { return false }
        return !isReadOnly
    }

    /// Ticking one loads it straight away.
    public func setKeepAwake(_ on: Bool, for id: UUID) {
        var ids = device.keepAwake ?? []
        if on { ids.insert(id) } else { ids.remove(id) }
        device.keepAwake = ids
        save()
        if on, let page = ensureSession(for: id) { sessionDelegate?.keepLoaded(page) }
    }

    /// Tabs auto-archive must not touch: marked Keep Loaded, shown, playing, in picture in picture, capturing or
    /// holding chosen files or unsent writing.
    private func archiveProtectedIDs() -> Set<UUID> {
        var ids = (device.keepAwake ?? []).union(tree.items.keys.filter(notifies))
        // Saved window records count too: at launch they hold the selection before a window attaches.
        for record in device.windows {
            if let spaceID = record.spaceID, let selected = record.selectedItemBySpace[spaceID] { ids.insert(selected) }
            if let split = record.split { ids.formUnion([split.leftItemID, split.rightItemID]) }
        }
        for window in regularWindows {
            if let selected = window.selectedItemID { ids.insert(selected) }
            if let split = window.split { ids.formUnion([split.leftItemID, split.rightItemID]) }
        }
        for page in sessions {
            let capturing = page.primaryWebView.map { $0.cameraCaptureState != .none || $0.microphoneCaptureState != .none } ?? false
            if page.hasPlayingAudio || page.hasPiPActive || capturing || page.holdsUnsentWork || isOnScreen(page.itemID) { ids.insert(page.itemID) }
        }
        return ids
    }
}
