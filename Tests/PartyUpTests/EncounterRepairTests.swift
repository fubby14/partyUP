import Foundation
import XCTest
@testable import PartyUp

final class EncounterRepairTests: XCTestCase {
    func testAllDisplayedBudgetsRoundTripAndFractionsStayExact() throws {
        for value in 0...CR.maximumBudget {
            XCTAssertEqual(CR.parseTotal(CR.label(value)), value)
        }
        let library = try Library.load()
        let draft = Draft()
        draft.mode = .random
        draft.count = 1
        var form = MonsterDraft()
        form.name = "Night Snail"
        let markdown = try MonsterMarkdown.encode(form.makeMonster())
        for (text, amount) in [("½", 4), ("1/2", 4), ("¼", 2), ("1/4", 2), ("⅛", 1), ("1 / 8", 1),
                               ("1⁄2", 4), ("1 1/2", 12), ("1½", 12), ("2 ⅞", 23)] {
            form.cr = text
            XCTAssertEqual(try form.makeMonster().cr8, amount, text)
            let card = markdown.replacingOccurrences(of: "cr: \"1/2\"", with: "cr: \"\(text)\"")
            XCTAssertEqual(try MonsterMarkdown.parse(card).cr8, amount, text)
            if amount <= 4 {
                draft.target = text
                draft.roll(library.monsters)
                XCTAssertTrue(draft.ready)
                XCTAssertEqual(draft.total, amount, text)
            }
        }
        XCTAssertNil(CR.parse("200⅛"))
        for invalid in ["4000⅛", "—", "1/0", "-1½", "2/3", "⅛½", "1//2", "/", "1.1", "NaN",
                        "1 2/2", "\(Int.max)⅛", "\(Int.max)/2", "1 \(Int.max)/8"] {
            XCTAssertNil(CR.parseTotal(invalid), invalid)
        }
        XCTAssertThrowsError(try MonsterMarkdown.parse(markdown.replacingOccurrences(of: "1/2", with: "1e1")))
    }

    func testHomePreservesBothDraftsAcrossBestiaryVisitAndResetsOnlyChosenMode() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = try Library.load(directory: folder)
        let wolf = try XCTUnwrap(library.monsters.first { $0.id == "wolf" })
        let spirit = try XCTUnwrap(library.specialForms.first { $0.id == "draconic-spirit" })
        let summon = try XCTUnwrap(spirit.resolve(level: 6, choice: "Cold", summonerHP: nil))
        let table = Table.inkPreview()
        table.begin(.custom, library: library)
        table.draft.picked = [wolf, summon, wolf]
        table.end()
        XCTAssertEqual(table.screen, .home)
        table.begin(.random, library: library)
        table.draft.count = 3
        table.draft.target = "½"
        table.draft.roll(library.monsters)
        let drawn = table.draft.picked
        XCTAssertEqual(drawn.count, 3)
        table.draft.pins = [1]
        table.end()
        try library.add(library.variantDraft(from: wolf).makeMonster())
        table.begin(.custom, library: library)
        XCTAssertEqual(table.draft.picked, [wolf, summon, wolf])
        XCTAssertEqual(table.draft.quantity(wolf), 2)
        table.startOver(.custom, library: library)
        XCTAssertTrue(table.draft.picked.isEmpty)
        table.end()
        XCTAssertNil(table.pausedDraft(.custom))
        table.begin(.random, library: library)
        XCTAssertEqual(table.draft.count, 3)
        XCTAssertEqual(table.draft.target, "½")
        XCTAssertEqual(table.draft.picked, drawn)
        XCTAssertEqual(table.draft.pins, [1])
        XCTAssertTrue(table.draft.ready)
        table.draft.target = "1/"
        table.end()
        table.begin(.random, library: library)
        XCTAssertEqual(table.draft.target, "1/")
        XCTAssertFalse(table.draft.ready)
        XCTAssertEqual(table.draft.picked, drawn)
        table.startOver(.random, library: library)
        XCTAssertEqual(table.draft.count, 2)
        XCTAssertEqual(table.draft.target, "3")
        XCTAssertTrue(table.draft.pins.isEmpty)
        XCTAssertTrue(table.draft.ready)
        table.prepare()
        table.start(totals: [3, 2, 1])
        table.end()
        XCTAssertNil(table.pausedDraft(.random))
    }

    func testEditedPersonalCardsRefreshAllCopiesAndPinsWithoutSilentlyChangingBudget() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = try Library.load(directory: folder)
        var form = MonsterDraft()
        form.name = "Night Snail"
        let old = try form.makeMonster()
        try library.add(old)
        let table = Table.inkPreview()
        for mode in [Screen.custom, .random] {
            table.begin(mode, library: library)
            table.draft.picked = [old, old]
            if mode == .random {
                table.draft.target = "1"
                table.draft.pins = [1]
            }
            XCTAssertTrue(table.draft.ready)
            table.end()
        }
        var edit = MonsterDraft(monster: old)
        edit.name = "Twilight Snail"
        edit.hp = "63"
        edit.cr = "1"  // The remaining slot can now take a CR 0 creature.
        let updated = try edit.makeMonster()
        try library.update(updated, replacing: old)
        table.begin(.custom, library: library)
        XCTAssertEqual(table.draft.picked, [updated, updated])
        table.end()
        table.begin(.random, library: library)
        XCTAssertEqual(table.draft.kept, [updated])
        XCTAssertEqual(table.draft.target, "1")
        XCTAssertFalse(table.draft.ready)
        XCTAssertNotNil(table.draft.message)
        table.draft.roll(library.monsters)
        XCTAssertTrue(table.draft.ready)
        XCTAssertEqual(table.draft.kept, [updated])
    }
}
