import Foundation
import Testing
@testable import NookTabsCore

struct SplitFavoriteTests {
    private let partner = URL(string: "https://example.com/notes")!

    @Test func favoriteKeepsItsPartnerThroughEncoding() throws {
        var fixture = Fixture()
        let mail = fixture.tab("mail", in: .favorites(spaceID: fixture.spaceA))
        try fixture.tree.setSplitURL(mail, partner, now: fixedNow)
        let item = try #require(fixture.tree.item(mail))
        let decoded = try JSONDecoder().decode(Item.self, from: JSONEncoder().encode(item))
        #expect(decoded.splitURL == partner)
    }

    @Test func onlyFavoritesTakeOne() throws {
        var fixture = Fixture()
        let loose = fixture.tab("loose", in: .tabs(spaceID: fixture.spaceA))
        #expect(throws: TreeError.self) { try fixture.tree.setSplitURL(loose, partner, now: fixedNow) }
    }

    @Test func leavingFavoritesDropsIt() throws {
        var fixture = Fixture()
        let mail = fixture.tab("mail", in: .favorites(spaceID: fixture.spaceA))
        try fixture.tree.setSplitURL(mail, partner, now: fixedNow)
        try fixture.tree.move(mail, to: .pinned(spaceID: fixture.spaceA), after: nil, now: fixedNow)
        #expect(fixture.tree.item(mail)?.splitURL == nil)
    }
}
