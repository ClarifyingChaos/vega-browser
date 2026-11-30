// Licensed under GPL-3.0. See LICENSE.

import Foundation
import NookTabsCore

/// Where an item was before a move.
struct Placed: Equatable {
    let id: UUID
    let parent: Parent
    let after: UUID?
    let apart: Bool
}

/// One thing the person did: a drag, a pin, a selection moved together.
struct MoveStep {
    let date: Date
    /// The private window it happened in; nil for the others. Command-Z never reaches across that line.
    let privateWindow: UUID?
    let edits: [[Placed]]
}

extension TabsController {
    /// Command-Z: takes back the newer of the last move or pin and the last closed tab.
    public func undoLast(in window: BrowserWindowState) {
        let closed = window.privateTree != nil ? window.privateClosed.last : device.closed.last
        let own = window.privateTree != nil ? window.id : nil
        guard let at = moveSteps.lastIndex(where: { $0.privateWindow == own }),
              closed.map({ moveSteps[at].date > $0.closedAt }) ?? true else {
            return reopenLastClosed(in: window)
        }
        let step = moveSteps.remove(at: at)
        isUndoingMove = true
        defer { isUndoingMove = false }
        // Newest edit first; within one, parents before what was in them.
        for edit in step.edits.reversed() {
            for was in edit {
                move(was.id, to: was.parent, after: was.after)
                setPinnedApart([was.id], was.apart)
            }
        }
    }
}
