// Licensed under GPL-3.0. See LICENSE.
//
//  ChromiumHistoryCheck.swift
//
//  Back and Forward of a Chromium page, with the pages from before it slept.
//
//    swiftc Packages/NookWeb/Sources/NookWeb/ChromiumHistory.swift Packages/NookWeb/Checks/ChromiumHistoryCheck.swift \
//           -o /tmp/chromium-history-check && /tmp/chromium-history-check
//

import Foundation

@main
struct ChromiumHistoryCheck {
    static func page(_ id: Int, _ name: String) -> ChromiumHistory.Page { .init(id: id, url: URL(string: "https://\(name).test"), title: name) }
    static func expect(_ history: ChromiumHistory, _ back: String, _ forward: String, _ why: String) {
        let got = (history.back.map(\.title).joined(), history.forward.map(\.title).joined())
        precondition(got == (back, forward), "\(why): \(got)")
        let ids = (history.back + history.forward).map(\.id)
        precondition(Set(ids).count == ids.count, "\(why): ids repeat")
    }

    static func main() {
        var h = ChromiumHistory()
        h.update([page(1, "a"), page(2, "b"), page(3, "c"), page(4, "d")], current: 2)
        expect(h, "ba", "d", "live")
        h.close()
        h.update([page(1, "c")], current: 0)
        expect(h, "ba", "d", "slept and woke")

        h.open(h.back[0])
        expect(h, "a", "cd", "back, before Chromium answers")
        h.update([page(9, "b")], current: 0)
        expect(h, "a", "cd", "back to an earlier page")
        h.open(h.forward[1])
        h.update([page(10, "d")], current: 0)
        expect(h, "cba", "", "two ahead from the menu")

        h.open(h.back[2])
        h.update([page(11, "a")], current: 0)
        h.update([page(12, "a")], current: 0)
        expect(h, "", "bcd", "a page replaced itself")
        h.update([page(12, "a"), page(13, "x")], current: 1)
        expect(h, "a", "", "a new page ends what was ahead")
        h.update([page(12, "a"), page(13, "x")], current: 0)
        expect(h, "", "x", "Chromium's own Back")
        h.update([], current: 0)
        expect(h, "", "x", "an empty answer changes nothing")
        print("ok")
    }
}
