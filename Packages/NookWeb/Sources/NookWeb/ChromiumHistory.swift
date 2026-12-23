// Licensed under GPL-3.0. See LICENSE.

import Foundation

/// The pages behind and ahead of Chromium's, nearest first: its own (`live`), and around them those from before its page
/// was made, when the tab slept or was WebKit's. Chromium cannot be given a history, so Vega opens the earlier ones itself.
public struct ChromiumHistory: Equatable {
    public struct Page: Equatable {
        /// Chromium's number for it, or below zero for an earlier page.
        public let id: Int, url: URL?, title: String
        public init(id: Int, url: URL?, title: String) { (self.id, self.url, self.title) = (id, url, title) }
        public var isEarlier: Bool { id < 0 }
    }

    public var back: [Page] { (current.map { live[..<$0].reversed() } ?? []) + earlierBack }
    public var forward: [Page] { (current.map { Array(live[($0 + 1)...]) } ?? []) + earlierForward }
    private var live: [Page] = [], current: Int?
    private var earlierBack: [Page] = [], earlierForward: [Page] = []

    /// `back` and `forward`, nearest first, of a page Chromium takes over.
    public init(back: [Page] = [], forward: [Page] = []) {
        earlierBack = back.enumerated().map { Page(id: -1 - 2 * $0, url: $1.url, title: $1.title) }
        earlierForward = forward.enumerated().map { Page(id: -2 - 2 * $0, url: $1.url, title: $1.title) }
    }

    /// Chromium's own list, as it says it.
    public mutating func update(_ pages: [Page], current now: Int) {
        guard pages.indices.contains(now) else { return }
        // A new page after the shown one: nothing is ahead any more. A page that replaced itself stays in its place.
        if let current, now > current, !live.contains(where: { $0.id == pages[now].id }) { earlierForward = [] }
        (live, current) = (pages, now)
    }

    /// Chromium's page is gone: all of it is from before now.
    public mutating func close() { self = Self(back: back, forward: forward) }

    /// Chromium starts afresh at `page`, an earlier one; the pages between lie the other way.
    public mutating func open(_ page: Page) {
        let shown = current.map { [live[$0]] } ?? []
        if let i = back.firstIndex(of: page) {
            self = Self(back: Array(back[(i + 1)...]), forward: back[..<i].reversed() + shown + forward)
        } else if let i = forward.firstIndex(of: page) {
            self = Self(back: forward[..<i].reversed() + shown + back, forward: Array(forward[(i + 1)...]))
        }
    }
}
