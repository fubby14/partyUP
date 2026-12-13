import Foundation
import XCTest
@testable import PartyUp

final class MonsterEditTests: XCTestCase {
    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("PartyUpEdit-\(UUID())")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    private func card(_ name: String, id: String = "") throws -> Monster {
        var draft = MonsterDraft()
        draft.name = name
        draft.id = id
        return try draft.makeMonster()
    }

    func testPreviewRenameAndSecondSaveKeepIdentityCreditsAndPlayableStats() throws {
        let root = try directory()
        let library = try Library.load(directory: root)
        let priest = try XCTUnwrap(library.monsters.first { $0.id == "priest" })
        var copy = library.variantDraft(from: priest)
        copy.id = "archive/card-17"
        copy.name = "Violet Curate"
        let original = try copy.makeMonster()
        try library.add(original)
        let file = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .first { $0.pathExtension == "md" })
        let before = try Data(contentsOf: file)

        var rename = MonsterDraft(monster: original)
        rename.name = "Reed Oracle"
        let first = try rename.makeMonster()
        XCTAssertEqual(first.id, original.id)
        try library.checkEdit(first, replacing: original)
        XCTAssertEqual(library.myMonsters, [original])
        XCTAssertEqual(try Data(contentsOf: file), before)
        try library.update(first, replacing: original)
        XCTAssertEqual(library.myMonsters, [first])
        XCTAssertEqual(try BestiaryStore.readMonster(at: file), first)
        XCTAssertFalse(library.monsters.contains { $0.matches("Violet Curate") })

        var edit = MonsterDraft(monster: first)
        let unused = try XCTUnwrap((1...1600).first { cr in !library.monsters.contains { $0.cr8 == cr } })
        edit.cr = CR.input(unused)
        edit.hp = "72"
        edit.ac = "16"
        edit.initiative = "-3"
        edit.kind = "Tiny Fey"
        edit.speed = "Fly 40 ft."
        edit.abilities = ["5", "17", "16", "11", "20", "19"]
        edit.tags = "bellmarsh, nocturnal"
        edit.details = [.init(name: "Senses", text: "Hears every bell.")]
        edit.traits = [.init(name: "Reeds", text: "Invisible in tall grass.")]
        edit.actions = [.init(name: "Whistle", text: "Call a flock.\n\nWait one turn.")]
        edit.spells = [.init(name: "Hush", text: "One bell falls silent.")]
        let second = try edit.makeMonster()
        try library.checkEdit(second, replacing: first)
        try library.update(second, replacing: first)
        XCTAssertEqual(library.myMonsters, [second])
        let history = try XCTUnwrap(original.credits)
        let savedCredits = try XCTUnwrap(second.credits)
        XCTAssertEqual(Array(savedCredits.prefix(history.count)), history)
        XCTAssertTrue(savedCredits.contains { $0.text.contains(library.notice.trimmingCharacters(in: .whitespacesAndNewlines)) })
        XCTAssertTrue(savedCredits.last?.text.contains("HP") == true)
        XCTAssertThrowsError(try library.update(first, replacing: original))
        XCTAssertEqual(try BestiaryStore.readMonster(at: file), second)

        let reopened = try Library.load(directory: root)
        XCTAssertTrue(reopened.warnings.isEmpty)
        XCTAssertEqual(reopened.myMonsters, [second])
        XCTAssertTrue(reopened.monsters.contains(priest))
        for query in ["Reed Oracle", "BELLMARSH", original.id] {
            XCTAssertEqual(reopened.monsters.filter { $0.matches(query) }, [second])
        }
        XCTAssertEqual(EncounterBuilder.roll(bestiary: reopened.monsters, count: 1, totalCR8: unused), [second])
    }

    func testRejectsIDChangesBundledCardsInvalidDataAndCaseCollisions() throws {
        let root = try directory()
        let library = try Library.load(directory: root)
        let original = try card("Rain Moth")
        let other = try card("Cloud Moth")
        let bundled = try XCTUnwrap(library.monsters.first { $0.id == "priest" })
        try library.add(original)
        try library.add(other)
        let snapshot = library.myMonsters
        var invalid = original
        invalid.tags = [""]
        let attempts = try [
            invalid, bundled, card("Rain Moth", id: "local/new-id"), card("Rain Moth", id: bundled.id),
            card("cLoUd mOtH", id: original.id), card("pRiEsT", id: original.id),
            card("dRaCoNiC sPiRiT", id: original.id)
        ]
        for replacement in attempts {
            XCTAssertThrowsError(try library.checkEdit(replacement, replacing: original))
            XCTAssertThrowsError(try library.update(replacement, replacing: original))
        }
        let impostor = try card("Ink Priest", id: bundled.id)
        XCTAssertThrowsError(try library.checkEdit(impostor, replacing: bundled))
        XCTAssertThrowsError(try library.update(impostor, replacing: bundled))
        XCTAssertEqual(library.myMonsters, snapshot)
        XCTAssertEqual(try Library.load(directory: root).myMonsters, snapshot)
    }

    func testNoOpPreservesFormattingAndDetectsExternalWhitespaceChanges() throws {
        let root = try directory()
        let file = root.appendingPathComponent("Field notes.md")
        let original = try card("Sea Moth")
        let bytes = try BestiaryStore.document(for: original) + Data("\n\n".utf8)
        try bytes.write(to: file)
        let library = try Library.load(directory: root)
        try library.update(original, replacing: original)
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        let outside = bytes + Data("\n".utf8)
        try outside.write(to: file)
        XCTAssertThrowsError(try library.update(original, replacing: original))
        XCTAssertEqual(try Data(contentsOf: file), outside)
    }

    func testSaveRechecksANameTakenAfterPreview() throws {
        let root = try directory()
        let library = try Library.load(directory: root)
        let original = try card("Mist Moth")
        let replacement = try card("Moon Moth", id: original.id)
        try library.add(original)
        try library.checkEdit(replacement, replacing: original)
        let outside = try card("MOON MOTH")
        let file = root.appendingPathComponent("z-new.md")
        try BestiaryStore.document(for: outside).write(to: file)
        XCTAssertThrowsError(try library.update(replacement, replacing: original))
        let reopened = try Library.load(directory: root)
        XCTAssertTrue(reopened.warnings.isEmpty)
        XCTAssertTrue(reopened.myMonsters.contains(original))
        XCTAssertTrue(reopened.myMonsters.contains(outside))
    }

    func testExistingSRDOverlapStaysEditableAtItsActualMarkdownPath() throws {
        let root = try directory()
        let file = root.appendingPathComponent("Kept by the door.markdown")
        let original = try card("Priest", id: "priest")
        try BestiaryStore.document(for: original).write(to: file)
        let library = try Library.load(directory: root)
        let shadow = try XCTUnwrap(library.monsters.first { !$0.isPersonal && $0.sourceID == original.id })
        var edit = MonsterDraft(monster: original)
        edit.hp = "45"
        let replacement = try edit.makeMonster()
        try library.checkEdit(replacement, replacing: original)
        try library.update(replacement, replacing: original)
        XCTAssertTrue(library.monsters.contains(shadow))
        XCTAssertEqual(try BestiaryStore.readMonster(at: file), replacement)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), [file.lastPathComponent])
        XCTAssertEqual(try Library.load(directory: root).myMonsters, [replacement])
    }

    func testExternalChangesMovesAndDeletionNeverGetOverwritten() throws {
        let root = try directory()
        let file = root.appendingPathComponent("Original.markdown")
        let original = try card("Moss Moth")
        let replacement = try card("Moon Moth", id: original.id)
        let bytes = try BestiaryStore.document(for: original)
        try bytes.write(to: file)
        let library = try Library.load(directory: root)
        let outside = try BestiaryStore.document(for: card("Elsewhere", id: original.id))
        try outside.write(to: file)
        XCTAssertThrowsError(try library.update(replacement, replacing: original))
        XCTAssertEqual(try Data(contentsOf: file), outside)

        try bytes.write(to: file)
        let moved = root.appendingPathComponent("Moved.md")
        try FileManager.default.moveItem(at: file, to: moved)
        XCTAssertThrowsError(try library.update(replacement, replacing: original))
        XCTAssertEqual(try Data(contentsOf: moved), bytes)
        try FileManager.default.removeItem(at: moved)
        XCTAssertThrowsError(try library.update(replacement, replacing: original))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
        XCTAssertEqual(library.myMonsters, [original])
    }
}
