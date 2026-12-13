import Foundation
import XCTest
@testable import PartyUp

final class BestiaryStoreTests: XCTestCase {
    private func folder() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("BestiaryTests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    private func example() throws -> Monster {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Examples/bell-hound.md")
        return try BestiaryStore.readMonster(at: file)
    }

    func testImportReviewSaveReloadAndCombat() throws {
        let root = try folder()
        let library = try Library.load(directory: root.appendingPathComponent("Bestiary"))
        let originalCount = library.monsters.count
        let hound = try example()
        let source = root.appendingPathComponent("from-DM.md")
        let bytes = try BestiaryStore.document(for: hound)
        try bytes.write(to: source)
        let reviewed = try MonsterDraft(monster: BestiaryStore.readMonster(at: source)).makeMonster()
        XCTAssertEqual(reviewed, hound)
        XCTAssertEqual(library.monsters.count, originalCount)
        try library.add(reviewed)
        XCTAssertEqual(try Data(contentsOf: source), bytes)
        XCTAssertEqual(library.monsters.count, originalCount + 1)
        for query in ["hound", "Forest", "lantern-wood", "small fey"] { XCTAssertTrue(reviewed.matches(query)) }
        let restored = try Library.load(directory: root.appendingPathComponent("Bestiary"))
        XCTAssertTrue(restored.warnings.isEmpty)
        XCTAssertEqual(restored.myMonsters, [hound])
        XCTAssertEqual(restored.monsters.filter { !$0.isPersonal }, try Library.load().monsters)
        let table = Table.inkPreview()
        table.begin(.custom, library: restored)
        table.draft.adjust(hound, by: 1)
        table.draft.adjust(hound, by: 1)
        table.prepare()
        let total = try XCTUnwrap(table.draft.rolls[hound.id])
        XCTAssertTrue((3...22).contains(total))
        table.rollParty { 15 }
        table.start(totals: try XCTUnwrap(table.partyTotals))
        let copies = try XCTUnwrap(table.combat?.order.filter { $0.monster == hound })
        XCTAssertEqual(copies.map(\.hp), [22, 22])
        XCTAssertEqual(copies.map(\.initiative), [total, total])
        XCTAssertNotEqual(copies[0].name, copies[1].name)
        table.combat?.changeHP(id: copies[0].id, delta: -6)
        XCTAssertEqual(table.combat?.order.filter { $0.monster == hound }.map(\.hp), [16, 22])
        table.combat?.undoHP()
        XCTAssertEqual(table.combat?.order.filter { $0.monster == hound }.map(\.hp), [22, 22])
    }

    func testGUIExportRoundTripAndRandomExactCR() throws {
        let root = try folder()
        let library = try Library.load(directory: root)
        var input = MonsterDraft()
        input.name = "Milk Moth"
        // CR 1/8 is shared by many bundled creatures. Select an unused eighth
        // so the single-creature draw always selects this personal card.
        let used = Set(library.monsters.map(\.cr8))
        input.cr = CR.input(try XCTUnwrap((1...1600).first { !used.contains($0) }))
        input.actions = [.init(name: "Blink", text: "Fade away.\n\nReappear five feet away.")]
        let moth = try input.makeMonster()
        try library.add(moth)
        let restored = try Library.load(directory: root)
        let export = try BestiaryStore.document(for: XCTUnwrap(restored.myMonsters.first))
        let file = try folder().appendingPathComponent("transfer.md")
        try export.write(to: file)
        XCTAssertEqual(try BestiaryStore.readMonster(at: file), moth)
        let table = Table.inkPreview()
        table.begin(.random, library: restored)
        table.draft.count = 1
        table.draft.target = input.cr
        table.draft.roll(restored.monsters)
        XCTAssertEqual(table.draft.picked, [moth])
        XCTAssertTrue(table.draft.ready)
        table.prepare()
        table.rollParty { 8 }
        table.start(totals: try XCTUnwrap(table.partyTotals))
        XCTAssertEqual(table.combat?.order.compactMap(\.monster), [moth])
    }

    func testDuplicatesAndReservedNamesNeverOverwrite() throws {
        let root = try folder()
        let library = try Library.load(directory: root)
        let stale = try Library.load(directory: root)
        let hound = try example()
        try library.add(hound)
        XCTAssertThrowsError(try library.add(hound))
        XCTAssertThrowsError(try stale.add(hound))
        var draft = MonsterDraft(monster: hound)
        draft.id = "local/new"
        draft.name = "bELL hOUND"
        XCTAssertThrowsError(try library.add(draft.makeMonster()))
        draft.name = "PrIesT"
        XCTAssertThrowsError(try library.add(draft.makeMonster()))
        draft.name = "New creature"
        draft.id = "priest"
        XCTAssertThrowsError(try library.add(draft.makeMonster()))
        XCTAssertThrowsError(try BestiaryStore.document(for: XCTUnwrap(library.monsters.first { !$0.isPersonal })))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).count, 1)
        XCTAssertEqual(try Library.load(directory: root).myMonsters, [hound])
    }

    func testUnreadableFilesAreSkippedAndRetained() throws {
        let root = try folder()
        let blocked = root.appendingPathComponent("lantern-wood__bell-hound.md")
        let malformed = Data([0xff, 0xfe])
        try malformed.write(to: blocked)
        try Data(repeating: 0x61, count: MonsterMarkdown.maxBytes + 1).write(to: root.appendingPathComponent("large.md"))
        try Data("not a card".utf8).write(to: root.appendingPathComponent("bad.md"))
        let library = try Library.load(directory: root)
        XCTAssertEqual(library.warnings.count, 3)
        XCTAssertThrowsError(try library.add(example()))
        XCTAssertEqual(try Data(contentsOf: blocked), malformed)
        var input = MonsterDraft()
        input.name = "Snow Bug"
        try library.add(input.makeMonster())
        let reopened = try Library.load(directory: root)
        XCTAssertEqual(reopened.myMonsters.map(\.name), ["Snow Bug"])
        XCTAssertEqual(reopened.warnings.count, 3)
    }
}
