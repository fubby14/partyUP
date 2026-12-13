import XCTest
@testable import PartyUp

final class ChallengePickerTests: XCTestCase {
    func testSortDirectionAndExactRatingsPreserveTheCatalog() throws {
        let library = try Library.load()
        let original = library.monsters
        let low = CatalogResults(library, search: "", rating: .lowFirst)
        let high = CatalogResults(library, search: "", rating: .highFirst)
        XCTAssertEqual(low.cards, original)
        XCTAssertEqual(low.count, 336)
        XCTAssertEqual(high.count, low.count)
        XCTAssertEqual(high.cards.map(\.cr8), original.map(\.cr8).sorted(by: >))
        XCTAssertEqual(library.challengeRatings, Set(original.map(\.cr8)).sorted())
        for value in library.challengeRatings {
            let exact = CatalogResults(library, search: "", rating: .only(value))
            XCTAssertTrue(exact.forms.isEmpty)
            XCTAssertEqual(exact.cards, original.filter { $0.cr8 == value })
            XCTAssertEqual(high.cards.filter { $0.cr8 == value }, exact.cards)
        }
        XCTAssertEqual(CatalogResults(library, search: "wolf", rating: .only(2)).cards.map(\.name),
                       ["Giant Wolf Spider", "Wolf"])
        XCTAssertEqual(CatalogResults(library, search: "wolf", rating: .only(240)).count, 0)
        XCTAssertEqual(library.monsters, original)
    }

    func testUnratedIsSeparateFromZeroAndPersonalRatingsFollowEdits() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = try Library.load(directory: folder)
        var form = MonsterDraft()
        form.name = "Moth of the Moon"
        form.cr = "none"
        let unrated = try form.makeMonster()
        try library.add(unrated)
        let none = CatalogResults(library, search: "", rating: .only(CR.unrated))
        XCTAssertEqual(none.forms.count, 5)
        XCTAssertEqual(none.cards, [unrated])
        XCTAssertTrue(none.expandForms)
        let zero = CatalogResults(library, search: "", rating: .only(0))
        XCTAssertEqual(zero.count, 30)
        XCTAssertTrue(zero.forms.isEmpty)
        XCTAssertFalse(library.challengeRatings.contains(CR.unrated))
        XCTAssertEqual(CatalogResults(library, search: "Draconic Spirit", rating: .only(CR.unrated)).count, 1)
        XCTAssertEqual(CatalogResults(library, search: "Draconic Spirit", rating: .only(0)).count, 0)

        form.name = "Moth of the Sun"
        form.tags = "lantern"
        form.cr = "2⅜"
        let sun = try form.makeMonster()
        try library.add(sun)
        XCTAssertTrue(library.challengeRatings.contains(19))
        XCTAssertEqual(CatalogResults(library, search: "lantern", rating: .only(19)).cards, [sun])
        let table = Table.inkPreview()
        table.begin(.custom, library: library)
        table.draft.picked = [unrated, sun, sun]
        table.draft.catalogRating = .only(19)
        table.draft.catalogSearch = "lantern"
        table.end()
        table.begin(.custom, library: library)
        XCTAssertEqual(table.draft.catalogRating, .only(19))
        XCTAssertEqual(table.draft.catalogSearch, "lantern")
        XCTAssertEqual(table.draft.picked, [unrated, sun, sun])
        table.end()
        var changed = MonsterDraft(monster: sun)
        changed.cr = "½"
        let updated = try changed.makeMonster()
        try library.update(updated, replacing: sun)
        table.begin(.custom, library: library)
        XCTAssertFalse(library.challengeRatings.contains(19))
        XCTAssertEqual(table.draft.catalogRating, .lowFirst)
        XCTAssertEqual(table.draft.picked, [unrated, updated, updated])
        table.startOver(.custom, library: library)
        XCTAssertEqual(table.draft.catalogSearch, "")
        XCTAssertEqual(table.draft.catalogRating, .lowFirst)
    }
}
