// Licensed under GPL-3.0. See LICENSE.
//
//  TabSwitcherState.swift
//  NookWeb
//
//  The Control-Tab switcher's place in a window's recent tabs: which tabs it shows (most recent
//  first, the current one at the front) and which is highlighted. Foundation only, checked by
//  `Checks/TabSwitcherStateCheck.swift`.
//

import Foundation

public struct TabSwitcherState: Equatable, Sendable {
    public private(set) var items: [UUID]
    public private(set) var index: Int
    /// Whether the card is drawn; it waits `presentDelay` so a quick tap switches with no flash.
    public var isPresented = false

    public static let presentDelay: TimeInterval = 0.1

    public static func shouldPresent(elapsed: TimeInterval) -> Bool { elapsed >= presentDelay }

    /// Opens on the tab you were on before this one (or the oldest, going backwards), as Arc's
    /// does; nil when there is nothing to switch to.
    public static func start(items: [UUID], step: Int) -> TabSwitcherState? {
        guard items.count > 1 else { return nil }
        return TabSwitcherState(items: items, index: step >= 0 ? 1 : items.count - 1, isPresented: false)
    }

    public mutating func advance(by step: Int) {
        index = ((index + step) % items.count + items.count) % items.count
    }

    /// Takes a closed tab out, the highlight staying on its tab or, when that closed, the one after it. False when
    /// fewer than two are left, so there is nothing to switch between.
    public mutating func remove(_ id: UUID) -> Bool {
        guard let gone = items.firstIndex(of: id) else { return items.count > 1 }
        items.remove(at: gone)
        if gone < index { index -= 1 }
        index = max(0, min(index, items.count - 1))
        return items.count > 1
    }

    public var highlighted: UUID { items[index] }
}
