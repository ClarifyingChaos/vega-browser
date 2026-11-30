// Licensed under GPL-3.0. See LICENSE.
import Foundation
import Testing
@testable import NookTabsCore

/// Pinned items below the space's folder, apart from those in it.
struct PinnedApartTests {
    @Test func folderItemsComeFirstThenThoseApart() {
        var fixture = Fixture()
        let pinned = Parent.pinned(spaceID: fixture.spaceA)
        let loose = fixture.tab("loose", in: pinned)
        fixture.tab("kept", in: pinned)
        fixture.tree.setPinnedApart([loose], true, now: fixedNow)
        let rows = fixture.tree.visibleRows(space: fixture.spaceA, openFolders: [])
        #expect(rows.map(\.item.displayTitle) == ["kept", "loose"])
    }

    @Test func movingElsewhereForgetsTheGroupAndReorderingKeepsIt() throws {
        var fixture = Fixture()
        let pinned = Parent.pinned(spaceID: fixture.spaceA)
        let one = fixture.tab("one", in: pinned)
        let two = fixture.tab("two", in: pinned)
        fixture.tree.setPinnedApart([one], true, now: fixedNow)
        try fixture.tree.move(one, to: pinned, after: two, now: fixedNow)
        #expect(fixture.tree.item(one)?.pinnedApart == true)
        try fixture.tree.move(one, to: .tabs(spaceID: fixture.spaceA), after: nil, now: fixedNow)
        #expect(fixture.tree.item(one)?.pinnedApart == nil)
    }

    @Test func onlyPinnedItemsTakeTheMarkAndANewFolderJoinsItsNeighbour() throws {
        var fixture = Fixture()
        let pinned = Parent.pinned(spaceID: fixture.spaceA)
        let loose = fixture.tab("loose", in: pinned)
        let today = fixture.tab("today", in: .tabs(spaceID: fixture.spaceA))
        fixture.tree.setPinnedApart([loose, today], true, now: fixedNow)
        #expect(fixture.tree.item(today)?.pinnedApart == nil)
        let folder = UUID()
        try fixture.tree.createFolder(id: folder, title: "f", in: pinned, after: loose, now: fixedNow)
        #expect(fixture.tree.item(folder)?.pinnedApart == true)
    }

    @Test func theMarkIsSavedAndItemsWithoutItStayInTheFolder() throws {
        var fixture = Fixture()
        let loose = fixture.tab("loose", in: .pinned(spaceID: fixture.spaceA))
        let before = try JSONEncoder().encode(fixture.tree.item(loose))
        #expect(!String(decoding: before, as: UTF8.self).contains("pinnedApart"))
        #expect(try JSONDecoder().decode(Item.self, from: before).pinnedApart == nil)
        fixture.tree.setPinnedApart([loose], true, now: fixedNow)
        let after = try JSONEncoder().encode(fixture.tree.item(loose))
        #expect(try JSONDecoder().decode(Item.self, from: after).pinnedApart == true)
    }

    @Test func theMarkReachesTheOtherMacAndSoDoesTakingItOff() {
        var here = Fixture()
        let loose = here.tab("loose", in: .pinned(spaceID: here.spaceA))
        var there = here.tree
        func send(at seconds: TimeInterval) {
            let now = fixedNow.addingTimeInterval(seconds)
            let snapshot = SyncMerge.snapshot(of: here.tree, deviceID: UUID(), deviceName: "A", now: now)
            there.apply(SyncMerge.change(applying: snapshot, to: there))
        }
        here.tree.setPinnedApart([loose], true, now: fixedNow.addingTimeInterval(10))
        send(at: 20)
        #expect(there.item(loose)?.pinnedApart == true)
        here.tree.setPinnedApart([loose], false, now: fixedNow.addingTimeInterval(30))
        send(at: 40)
        #expect(there.item(loose)?.pinnedApart == nil)
    }
}
