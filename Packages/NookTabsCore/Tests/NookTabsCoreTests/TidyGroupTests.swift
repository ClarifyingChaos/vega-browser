// Licensed under GPL-3.0. See LICENSE.
import Foundation
import Testing
@testable import NookTabsCore

/// Tidy's groups: a name on each loose tab, which a moved tab takes from where it lands.
struct TidyGroupTests {
    @Test func namesAreSetAndCleared() throws {
        var fixture = Fixture()
        let today = Parent.tabs(spaceID: fixture.spaceA)
        let one = fixture.tab("one", in: today)
        let two = fixture.tab("two", in: today)
        try fixture.tree.setGroupNames([one: "Docs", two: "Docs"], now: fixedNow)
        #expect(fixture.tree.item(one)?.groupName == "Docs")
        let clear: [UUID: String?] = [two: nil]
        try fixture.tree.setGroupNames(clear, now: fixedNow)
        #expect(fixture.tree.item(two)?.groupName == nil)
    }

    @Test func aMovedTabJoinsTheGroupItLandsInAndLeavesItElsewhere() throws {
        var fixture = Fixture()
        let today = Parent.tabs(spaceID: fixture.spaceA)
        let docs = fixture.tab("docs", in: today)
        let loose = fixture.tab("loose", in: today)
        try fixture.tree.setGroupNames([docs: "Docs"], now: fixedNow)
        try fixture.tree.move(loose, to: today, after: docs, now: fixedNow)
        #expect(fixture.tree.item(loose)?.groupName == "Docs")
        try fixture.tree.move(loose, to: today, after: nil, now: fixedNow)
        #expect(fixture.tree.item(loose)?.groupName == nil)
        try fixture.tree.move(docs, to: .pinned(spaceID: fixture.spaceA), after: nil, now: fixedNow)
        #expect(fixture.tree.item(docs)?.groupName == nil)
    }

    @Test func survivesEncoding() throws {
        var fixture = Fixture()
        let one = fixture.tab("one", in: .tabs(spaceID: fixture.spaceA))
        try fixture.tree.setGroupNames([one: "Docs"], now: fixedNow)
        let item = try #require(fixture.tree.item(one))
        let decoded = try JSONDecoder().decode(Item.self, from: JSONEncoder().encode(item))
        #expect(decoded.groupName == "Docs")
    }
}
