import Foundation
import XCTest
@testable import PartyUp

final class VariantTests: XCTestCase {
    private func scratchDirectory() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("PartyUpVariants-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return folder
    }

    private func assertCopy(_ copy: Monster, of original: Monster) {
        XCTAssertTrue(copy.isPersonal)
        XCTAssertTrue(copy.id.hasPrefix("local/"))
        XCTAssertNotEqual(copy.id, original.id)
        XCTAssertNotEqual(copy.name.localizedCaseInsensitiveCompare(original.name), .orderedSame)
        XCTAssertEqual(copy.kind, original.kind)
        XCTAssertEqual(copy.cr8, original.cr8)
        XCTAssertEqual(copy.hp, original.hp)
        XCTAssertEqual(copy.ac, original.ac)
        XCTAssertEqual(copy.initiative, original.initiative)
        XCTAssertEqual(copy.sharesInitiative, original.sharesInitiative)
        XCTAssertEqual(copy.speed, original.speed)
        XCTAssertEqual(copy.abilities, original.abilities)
        XCTAssertEqual(copy.tags, original.tags)
        XCTAssertEqual(copy.details, original.details)
        XCTAssertEqual(copy.traits, original.traits)
        XCTAssertEqual(copy.actions, original.actions)
        XCTAssertEqual(copy.spells, original.spells)
    }

    private func assertSRDCredit(_ monster: Monster, source: Monster, notice: String) throws {
        let entries = try XCTUnwrap(monster.credits, monster.name)
        let credit = entries.map { $0.name + "\n" + $0.text }.joined(separator: "\n")
        let fullNotice = notice.trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertTrue(credit.contains(fullNotice), source.name)
        // The general notice also mentions a monster by name. Require a separate source reference.
        let provenance = credit.replacingOccurrences(of: fullNotice, with: "")
        XCTAssertTrue(provenance.contains(source.name), source.name)
        XCTAssertTrue(provenance.contains(String(source.page)), source.name)
    }

    func testEveryBundledCardBecomesAnIndependentPortableVariant() throws {
        let root = try scratchDirectory()
        let library = try Library.load()
        let originals = library.monsters
        XCTAssertFalse(originals.isEmpty)
        // Batch the imports, then reload once. Calling Library.add for each
        // card would re-parse the entire growing directory on every iteration.
        let recipient = BestiaryStore(directory: root.appendingPathComponent("Recipient"))
        var expected: [Monster] = []
        for (index, source) in originals.enumerated() {
            let copy = try library.variantDraft(from: source).makeMonster()
            assertCopy(copy, of: source)
            try assertSRDCredit(copy, source: source, notice: library.notice)
            let file = root.appendingPathComponent("transfer-\(index).md")
            let data = try BestiaryStore.document(for: copy)
            let markdown = String(decoding: data, as: UTF8.self)
            XCTAssertTrue(markdown.contains(library.notice.trimmingCharacters(in: .whitespacesAndNewlines)))
            try data.write(to: file)
            let imported = try BestiaryStore.readMonster(at: file)
            XCTAssertEqual(imported, copy)
            let reviewed = try MonsterDraft(monster: imported).makeMonster()
            XCTAssertEqual(reviewed, copy)
            try recipient.insert(reviewed)
            expected.append(reviewed)
            XCTAssertEqual(try Data(contentsOf: file), data)
        }
        XCTAssertEqual(library.monsters, originals)
        let reopened = try Library.load(directory: root.appendingPathComponent("Recipient"))
        XCTAssertTrue(reopened.warnings.isEmpty)
        XCTAssertEqual(reopened.myMonsters.count, originals.count)
        XCTAssertEqual(reopened.myMonsters.sorted { $0.id < $1.id }, expected.sorted { $0.id < $1.id })
        XCTAssertEqual(reopened.monsters.filter { !$0.isPersonal }, originals)
    }

    func testChangesAndSourceCreditSurviveAnotherGeneration() throws {
        let directory = try scratchDirectory()
        let library = try Library.load(directory: directory)
        let original = try XCTUnwrap(library.monsters.first { !$0.spells.isEmpty })
        var draft = library.variantDraft(from: original)
        draft.name = "The Glass Cantor"
        draft.hp = "81"
        let spell = try XCTUnwrap(draft.spells.indices.first)
        draft.spells[spell].text += "\n\nA bell sounds when the spell ends."
        let edited = try draft.makeMonster()
        XCTAssertEqual(edited.hp, 81)
        XCTAssertNotEqual(edited.spells, original.spells)
        try assertSRDCredit(edited, source: original, notice: library.notice)
        let history = try XCTUnwrap(edited.credits)
        XCTAssertTrue(history.contains { $0.text.contains(edited.name) && $0.text.contains("HP")
            && $0.text.localizedCaseInsensitiveContains("spells") })
        XCTAssertEqual(try draft.makeMonster(), edited, "Live preview must not append duplicate change notes")
        try library.add(edited)
        let restarted = try Library.load(directory: directory)
        let parent = try XCTUnwrap(restarted.myMonsters.first)
        XCTAssertEqual(parent, edited)
        let child = try restarted.variantDraft(from: parent).makeMonster()
        assertCopy(child, of: parent)
        try assertSRDCredit(child, source: original, notice: library.notice)
        let descendantHistory = try XCTUnwrap(child.credits)
        XCTAssertEqual(Array(descendantHistory.prefix(history.count)), history)
        XCTAssertTrue(descendantHistory.dropFirst(history.count).contains { $0.text.contains(parent.name) })
        try restarted.add(child)
        let exported = try BestiaryStore.document(for: child)
        XCTAssertEqual(try MonsterMarkdown.parse(String(decoding: exported, as: UTF8.self)), child)
        let reopened = try Library.load(directory: directory)
        XCTAssertTrue(reopened.warnings.isEmpty)
        XCTAssertEqual(reopened.myMonsters.count, 2)
        for expected in [original, parent, child] {
            XCTAssertEqual(reopened.monsters.first { $0.id == expected.id }, expected)
        }
    }

    func testBellHoundCopiesAreUniqueAndNeverReplaceTheOriginal() throws {
        let directory = try scratchDirectory()
        let example = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Examples/bell-hound.md")
        let sourceFile = directory.appendingPathComponent("original.md")
        let bytes = try Data(contentsOf: example)
        try bytes.write(to: sourceFile)
        let library = try Library.load(directory: directory)
        let hound = try XCTUnwrap(library.myMonsters.first)
        XCTAssertEqual(hound.name, "Bell Hound")
        for _ in 0..<3 {
            let copy = try library.variantDraft(from: hound).makeMonster()
            assertCopy(copy, of: hound)
            XCTAssertNil(copy.credits)
            XCTAssertFalse(library.monsters.contains { $0.id == copy.id })
            XCTAssertFalse(library.monsters.contains { $0.name.localizedCaseInsensitiveCompare(copy.name) == .orderedSame })
            let markdown = String(decoding: try BestiaryStore.document(for: copy), as: UTF8.self)
            XCTAssertFalse(markdown.contains("System Reference Document"))
            XCTAssertFalse(markdown.contains("dndbeyond.com/srd"))
            try library.add(copy)
        }
        var conflict = library.variantDraft(from: hound)
        conflict.id = hound.id
        XCTAssertThrowsError(try library.add(conflict.makeMonster()))
        conflict.id = "local/unused"
        conflict.name = hound.name.uppercased()
        XCTAssertThrowsError(try library.add(conflict.makeMonster()))
        XCTAssertEqual(try Data(contentsOf: sourceFile), bytes)
        let restored = try Library.load(directory: directory)
        XCTAssertTrue(restored.warnings.isEmpty)
        XCTAssertEqual(restored.myMonsters.count, 4)
        XCTAssertEqual(restored.myMonsters, library.myMonsters)
        XCTAssertTrue(restored.myMonsters.contains(hound))
    }

    func testGeneratedIDAlreadyBelongsToAnUnrelatedCard() throws {
        let directory = try scratchDirectory()
        let library = try Library.load(directory: directory)
        let source = try XCTUnwrap(library.monsters.first)
        let proposal = try library.variantDraft(from: source).makeMonster()
        var unrelated = MonsterDraft()
        unrelated.name = "Whistling Beetle"
        unrelated.id = proposal.id
        let occupant = try unrelated.makeMonster()
        try library.add(occupant)
        let copy = try library.variantDraft(from: source).makeMonster()
        assertCopy(copy, of: source)
        XCTAssertNotEqual(copy.id, occupant.id)
        try library.add(copy)
        let reopened = try Library.load(directory: directory)
        XCTAssertTrue(reopened.myMonsters.contains(occupant))
        XCTAssertTrue(reopened.myMonsters.contains(copy))
    }

    func testSavedVariantIsPlayableAlongsideItsSourceAndInExactRandomRolls() throws {
        let directory = try scratchDirectory()
        let library = try Library.load(directory: directory)
        let source = try XCTUnwrap(library.monsters.first { !$0.spells.isEmpty && !$0.sharesInitiative && $0.cr8 >= 0 })
        var draft = library.variantDraft(from: source)
        // Give the variant a unique CR so the random assertion is deterministic.
        let used = Set(library.monsters.map(\.cr8))
        let cr8 = try XCTUnwrap((1...1600).first { !used.contains($0) })
        draft.cr = CR.input(cr8)
        draft.initiative = "+6"
        draft.hp = "71"
        try library.add(draft.makeMonster())
        let reopened = try Library.load(directory: directory)
        let variant = try XCTUnwrap(reopened.myMonsters.first)
        let table = Table.inkPreview()
        table.begin(.custom, library: reopened)
        table.draft.adjust(source, by: 1)
        table.draft.adjust(variant, by: 1)
        table.prepare()
        XCTAssertEqual(Set(table.draft.rolls.keys), Set([source.id, variant.id]))
        let rolled = try XCTUnwrap(table.draft.rolls[variant.id])
        XCTAssertTrue((7...26).contains(rolled))
        table.rollParty { 10 }
        table.start(totals: try XCTUnwrap(table.partyTotals))
        let battle = try XCTUnwrap(table.combat)
        let actor = try XCTUnwrap(battle.order.first { $0.monster == variant })
        XCTAssertEqual(actor.hp, 71)
        XCTAssertEqual(actor.initiative, rolled)
        table.combat?.changeHP(id: actor.id, delta: -8)
        XCTAssertEqual(table.combat?.order.first { $0.id == actor.id }?.hp, 63)
        XCTAssertEqual(table.combat?.order.first { $0.monster == source }?.hp, source.hp)
        let fromCard = try reopened.variantDraft(from: variant).makeMonster()
        XCTAssertEqual(fromCard.hp, 71, "Use the saved maximum even while the combatant is wounded")
        XCTAssertEqual(reopened.myMonsters, [variant], "Discarding a draft leaves no new file")
        table.end()
        table.begin(.random, library: reopened)
        table.draft.count = 1
        table.draft.target = CR.input(cr8)
        table.draft.roll(reopened.monsters)
        XCTAssertTrue(table.draft.ready)
        XCTAssertEqual(table.draft.picked, [variant])
        table.prepare()
        table.rollParty { 10 }
        table.start(totals: try XCTUnwrap(table.partyTotals))
        XCTAssertEqual(table.combat?.order.compactMap(\.monster), [variant])
    }

    func testPersonalCreditsAndLongNameSurviveCopyAndStandaloneTransfer() throws {
        let folder = try scratchDirectory()
        let library = try Library.load(directory: folder)
        var original = MonsterDraft()
        original.name = String(repeating: "Å", count: 120)
        original.id = "folk/long-name"
        original.speed = "Swim 20 ft., Fly 40 ft."
        original.actions = [.init(name: "Echo", text: "One.\n\nTwo."), .init(name: "Echo", text: "Three.")]
        var parent = try original.makeMonster()
        parent.tags = ["marsh, coastal", "notes\\crossing"]
        let authors = [Entry(name: "Original author", text: "A. Reader\n\nFrom the spring collection.")]
        parent.credits = authors
        try library.add(parent)
        let copy = try library.variantDraft(from: parent).makeMonster()
        assertCopy(copy, of: parent)
        XCTAssertLessThanOrEqual(copy.name.count, 120)
        XCTAssertEqual(copy.credits?.first, authors.first)
        XCTAssertFalse(try MonsterMarkdown.encode(copy).contains("SRD 5.2.1"))
        let reimport = try MonsterMarkdown.parse(MonsterMarkdown.encode(copy))
        var review = MonsterDraft(monster: reimport)
        XCTAssertEqual(try review.makeMonster(), copy)
        review.name = "Low Tide"
        review.id = "local/low-tide"
        review.actions.removeFirst()
        let revised = try review.makeMonster()
        XCTAssertEqual(revised.credits?.first, authors.first)
        XCTAssertTrue(revised.credits?.last?.text.contains("actions") == true)
        let fresh = try Library.load(directory: try scratchDirectory())
        try fresh.add(revised)
        XCTAssertEqual(fresh.myMonsters, [revised])
        XCTAssertEqual(try Library.load(directory: folder).myMonsters, [parent])
    }
}
