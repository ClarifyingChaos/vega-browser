// Licensed under GPL-3.0. See LICENSE.
//
//  BrowserManager+UI.swift
//  Nook
//
//  Created by Bain Gurley on 17/09/2026.
//
//  The app side of NookUI's seam: the split view, the floating dialogs, the tab-closure
//  toast, the window accent, and the two AppKit services the shared menus need.
//

import AppKit
import SwiftUI
import NookTabsCore
import NookUI
import NookWeb

extension BrowserManager: TabActions {
    func setExtensionSet(ofProfile profile: UUID, to set: UUID?) {
        let profiles = tabs.profiles.map(\.id)
        ExtensionSetRegistry.shared.update({ sets, defaultSet in
            if let set { return sets.sync(profile, with: set, profiles: profiles, defaultSet: defaultSet) }
            return sets.separate(profile, profiles: profiles, defaultSet: defaultSet).garbage
        }, profile: profile)
    }

    var defaultExtensionSetID: UUID? { ExtensionSetRegistry.shared.defaultSetID }

    func enterSplit(with itemID: UUID, placeOnRight: Bool, in window: BrowserWindowState) {
        splitManager.enterSplit(with: itemID, placeOn: placeOnRight ? .right : .left, in: window)
    }

    /// Selects a favorite; one saved from a split opens its partner page beside it, unless it is already in a split.
    func openFavorite(_ itemID: UUID, in window: BrowserWindowState) {
        tabs.select(itemID, in: window)
        guard let url = tabs.item(itemID)?.splitURL,
              window.split.map({ $0.leftItemID != itemID && $0.rightItemID != itemID }) ?? true,
              let partner = tabs.open(url: url, in: window, placement: .background, from: itemID) else { return }
        splitManager.enterSplit(with: partner, in: window)
        window.backgroundOpened.removeAll { $0 == partner }
    }

    func separateSplit(in window: BrowserWindowState) {
        splitManager.separate(in: window)
    }

    func editPinnedURL(url: URL, title: String, onSave: @escaping (URL) -> Void) {
        dialogManager.showDialog(
            EditPinnedURLDialog(
                url: url,
                title: title,
                onSave: { [weak self] newURL in
                    onSave(newURL)
                    self?.dialogManager.closeDialog()
                },
                onCancel: { [weak self] in self?.dialogManager.closeDialog() }
            )
        )
    }

    func presentSpaceCreation(onCreate:@escaping (String, String) -> Void) {
        dialogManager.showDialog(
            SpaceCreationDialog(
                onCreate: { [weak self] name, accentHex in
                    onCreate(name, accentHex)
                    self?.dialogManager.closeDialog()
                },
                onCancel: { [weak self] in self?.dialogManager.closeDialog() }
            )
        )
    }

    func confirmSpaceDeletion(spaceName: String, tabCount: Int, isLastSpace: Bool, onDelete: @escaping () -> Void) {
        // FORK: a system alert with a destructive button (HIG, Alerts).
        if isLastSpace {
            SystemAlert.present(SystemAlert.make("You can't delete the last space", "Create another space first.", buttons: ["OK"])) { _ in }
            return
        }
        let alert = SystemAlert.make("Delete \u{201C}\(spaceName)\u{201D}?", "You can't undo this.",
                                     style: .warning, buttons: ["Delete", "Cancel"])
        alert.buttons.first?.hasDestructiveAction = true
        alert.subject = ("square.grid.2x2", spaceName, tabCount == 1 ? "1 tab" : "\(tabCount) tabs")
        SystemAlert.present(alert) { response in
            if response == .alertFirstButtonReturn { onDelete() }
        }
    }

    func openSpaceSettings() {
        openSettings(tab: .spaces)
    }

    var accentColor: Color {
        gradientColorManager.accentColor
    }

    func copyToPasteboard(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }

    /// A control's name for its hover label, with its keys beside it as a menu row shows them.
    func named(_ title: String, _ action: ShortcutAction) -> String {
        shortcutText(action.rawValue).map { "\(title)  \($0)" } ?? title
    }

    func shortcutText(_ action: String) -> String? {
        guard let keys = ShortcutAction(rawValue: action).flatMap({ keyboardShortcutManager?.shortcut(for: $0) })?.keyCombination,
              !keys.key.isEmpty else { return nil }
        return keys.displayString
    }

    func share(_ url: URL) {
        let picker = NSSharingServicePicker(items: [url as NSURL])
        guard let window = NSApp.keyWindow else { return }
        picker.show(relativeTo: .zero, of: window.contentView ?? NSView(), preferredEdge: .minY)
    }
}
