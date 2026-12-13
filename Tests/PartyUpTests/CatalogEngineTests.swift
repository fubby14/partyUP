import Foundation
import XCTest
@testable import PartyUp

final class CatalogEngineTests: XCTestCase {
    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("PartyUpCatalog-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    private func card(_ id: String, cr8: Int = 8, name: String? = nil) -> Monster {
        Monster(id: id, name: name ?? id, kind: "Test creature", cr8: cr8, ac: 11, hp: 23,
                initiative: 2, speed: "30 ft.", abilities: Array(repeating: 10, count: 6),
                details: [], traits: [], actions: [], spells: [], page: 0)
    }

    func testCatalogGrowthKeepsLocalCardsAndOriginalFileBytes() throws {
        let folder = try directory()
        let bundled = try Library.load().monsters
        let wolf = try XCTUnwrap(bundled.first { $0.id == "wolf" })
        let priest = try XCTUnwrap(bundled.first { $0.id == "priest" })
        let gargoyle = try XCTUnwrap(bundled.first { $0.id == "gargoyle" })
        let locals = [
            card("local/moon", name: wolf.name.uppercased()), // same name, different ID
            card(priest.id, name: "Pocket Lantern"),          // same ID, different name
            card(gargoyle.id, name: gargoyle.name)            // both overlap
        ]
        // A pre-existing profile can contain names and IDs a later SRD adds.
        var originals: [URL: Data] = [:]
        for (i, monster) in locals.enumerated() {
            let url = folder.appendingPathComponent("old-\(i).md")
            let text = try MonsterMarkdown.encode(monster).replacingOccurrences(of: "\n", with: "\r\n")
            let bytes = Data(text.utf8)
            try bytes.write(to: url)
            originals[url] = bytes
        }
        let library = try Library.load(directory: folder)
        XCTAssertTrue(library.warnings.isEmpty)
        XCTAssertEqual(library.monsters.count, bundled.count + locals.count)
        XCTAssertEqual(Set(library.monsters.map(\.id)).count, library.monsters.count)
        XCTAssertEqual(library.myMonsters.count, locals.count)
        for (local, source) in zip(locals, [wolf, priest, gargoyle]) {
            let personal = try XCTUnwrap(library.myMonsters.first { $0.id == local.id })
            XCTAssertEqual(personal, local)
            let export = try BestiaryStore.document(for: personal)
            XCTAssertEqual(try MonsterMarkdown.parse(String(decoding: export, as: UTF8.self)), local)
            let srd = try XCTUnwrap(library.monsters.first { !$0.isPersonal && $0.sourceID == source.id })
            XCTAssertEqual(srd.name, source.name)
            XCTAssertNotEqual(srd.id, personal.id)
            XCTAssertTrue(srd.displayName.contains("SRD"))
            XCTAssertNotEqual(srd.displayName, personal.displayName)
        }

        let shadow = try XCTUnwrap(library.monsters.first { !$0.isPersonal && $0.sourceID == gargoyle.id })
        let personal = locals[2]
        let draft = Draft()
        draft.picked = [personal, shadow, personal]
        draft.rollInitiative()
        XCTAssertEqual(Set(draft.rolls.keys), Set([personal.id, shadow.id]))
        var battle = Combat(party: [], totals: [], monsters: draft.picked, rolls: draft.rolls)
        let srdActor = try XCTUnwrap(battle.order.first { $0.monster == shadow })
        XCTAssertEqual(srdActor.name, shadow.displayName)
        battle.changeHP(id: srdActor.id, delta: -3)
        XCTAssertEqual(battle.order.filter { $0.monster == personal }.map(\.hp), [23, 23])

        // The original SRD ID must remain reserved even when its display ID changed.
        XCTAssertThrowsError(try library.add(card(wolf.id, name: "Unrelated")))
        XCTAssertThrowsError(try library.add(card("local/other", name: priest.name.uppercased())))
        XCTAssertThrowsError(try library.add(personal))
        try library.add(card("local/extra", name: "Cloud Teapot"))
        let reopened = try Library.load(directory: folder)
        XCTAssertEqual(reopened.monsters, library.monsters)
        XCTAssertTrue(reopened.monsters.contains(shadow))
        for (url, bytes) in originals { XCTAssertEqual(try Data(contentsOf: url), bytes) }
    }

    func testConflictsWithinPersonalFilesStillWarnAndPreserveFiles() throws {
        let folder = try directory()
        let first = card("local/first", name: "Lamp")
        let cards = [first, card(first.id, name: "Moon"), card("local/third", name: "LAMP")]
        for (index, monster) in cards.enumerated() {
            try BestiaryStore.document(for: monster).write(to: folder.appendingPathComponent("\(index).md"))
        }
        let library = try Library.load(directory: folder)
        XCTAssertEqual(library.myMonsters, [first])
        XCTAssertEqual(library.warnings.count, 2)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 3)
    }

    func testNoCRIsNotCRZeroAndPinsCountAsCreatures() throws {
        let form = card("form", cr8: -1)
        let zero = card("zero", cr8: 0)
        let other = card("other", cr8: 0)
        let tiny = card("tiny", cr8: 1)
        let pool = [form, zero, other, tiny]
        XCTAssertEqual(EncounterBuilder.targets(bestiary: pool, count: 2), [0, 1, 2])
        XCTAssertEqual(EncounterBuilder.targets(bestiary: pool, count: 2, kept: [tiny]), [1, 2])
        XCTAssertEqual(EncounterBuilder.targets(bestiary: pool, count: 2, kept: [form]), [])
        XCTAssertNil(EncounterBuilder.roll(bestiary: [form], count: 1, totalCR8: 0))
        XCTAssertNil(EncounterBuilder.roll(bestiary: pool, count: 2, totalCR8: 0, kept: [form]))
        XCTAssertNil(EncounterBuilder.roll(bestiary: pool, count: 2, totalCR8: 1, kept: [zero, zero]))
        XCTAssertEqual(EncounterBuilder.roll(bestiary: pool, count: 2, totalCR8: 0,
                                            kept: [zero], previous: [zero, zero]), [zero, other])
        let locked = Array(repeating: zero, count: 20)
        XCTAssertEqual(EncounterBuilder.roll(bestiary: pool, count: 20, totalCR8: 0,
                                            kept: locked, previous: locked), locked)
    }

    func testSummonGroupFollowsChosenDuplicatePartyMemberIncludingTies() throws {
        let table = Table(store: PartyStore(url: try directory().appendingPathComponent("party.json")))
        try table.saveParty(["P", "P", "Q"])
        var summon = card("Echo", cr8: -1)
        summon.sharedInitiative = true
        let caster = card("Caster")
        table.draft.picked = [summon, caster, summon]
        XCTAssertEqual(table.draft.unratedCount, 2)
        XCTAssertEqual(table.draft.total, caster.cr8)
        table.prepare()
        XCTAssertEqual(table.summonerOptions.map(\.name), ["P 1", "P 2", "Q", "Caster"])
        XCTAssertEqual(table.summoner(for: summon)?.id, .party(0))
        XCTAssertNil(table.sharedTotal(for: summon))
        table.rollParty { 11 }
        table.draft.summoners[summon.id] = .party(1)
        table.enterPartyTotal("-3", at: 1)
        XCTAssertEqual(table.sharedTotal(for: summon), -3)
        table.enterPartyTotal("", at: 1)
        XCTAssertNil(table.sharedTotal(for: summon))
        table.rollParty { 11 }
        var count = 0
        table.draft.rollInitiative { count += 1; return 9 }
        XCTAssertEqual(count, 1)
        XCTAssertEqual(table.draft.rolls, [caster.id: 11])
        let totals = try XCTUnwrap(table.partyTotals)
        let preview = table.battle(totals: totals)
        table.start(totals: totals)
        let actual = try XCTUnwrap(table.combat)
        XCTAssertEqual(actual.order.map(\.name), ["P 1", "P 2", "Echo 1", "Echo 2", "Q", "Caster"])
        XCTAssertEqual(actual.order.map(\.name), preview.order.map(\.name))
        XCTAssertTrue(actual.order.allSatisfy { $0.initiative == 11 })
    }

    func testSummonsTrackSpecificCreatureCopiesRerollsAndRemovedLeaders() throws {
        let table = Table.inkPreview()
        let caster = card("Caster")
        var a = card("First", cr8: -1)
        var b = card("Second", cr8: -1)
        a.sharedInitiative = true
        b.sharedInitiative = true
        table.draft.picked = [a, b, caster, caster]
        table.prepare()
        table.rollParty { 4 }
        table.draft.summoners[a.id] = .creature(caster.id, 1)
        table.draft.summoners[b.id] = .creature(caster.id, 0)
        table.draft.rollInitiative { 10 }
        XCTAssertEqual(table.sharedTotal(for: a), 12)
        table.draft.rollInitiative { 18 }
        XCTAssertEqual(table.sharedTotal(for: a), 20)
        let preview = table.battle(totals: try XCTUnwrap(table.partyTotals))
        XCTAssertEqual(preview.order.prefix(4).map(\.name), ["Caster 1", "Second", "Caster 2", "First"])
        table.draft.picked = [a, b]
        table.draft.rollInitiative { XCTFail("No d20 for a linked group"); return 1 }
        XCTAssertTrue(table.draft.rolls.isEmpty)
        XCTAssertEqual(table.summoner(for: a)?.id, .party(0))
        XCTAssertEqual(table.sharedTotal(for: a), 7)
        table.start(totals: try XCTUnwrap(table.partyTotals))
        let order = try XCTUnwrap(table.combat?.order)
        XCTAssertEqual(order.prefix(3).map(\.name), [table.party[0], "First", "Second"])
        XCTAssertEqual(order.prefix(3).map(\.initiative), [7, 7, 7])
    }

    func testExactTargetMasksAgreeWithSmallExhaustiveDraws() throws {
        for costs in [[0, 1, 4, 8, 24], [1, 2, 8, 40], [0], [8]] {
            let pool = costs.map { card("card-\($0)", cr8: $0) }
            let pinned = try XCTUnwrap(pool.last)
            var expected = Set<Int>()
            for first in costs {
                for second in costs {
                    for third in costs { expected.insert(first + second + third + pinned.cr8) }
                }
            }
            XCTAssertEqual(EncounterBuilder.targets(bestiary: pool, count: 4, kept: [pinned]), expected.sorted())
            for total in expected {
                let result = try XCTUnwrap(EncounterBuilder.roll(bestiary: pool, count: 4,
                                                                totalCR8: total, kept: [pinned]))
                XCTAssertEqual(result.first, pinned)
                XCTAssertEqual(result.count, 4)
                XCTAssertEqual(result.reduce(0) { $0 + $1.cr8 }, total)
            }
        }
    }

    func testFullCatalogRerollAtMaximumBudgetAndFractionalLowEnd() throws {
        let pool = try Library.load().monsters
        let rated = pool.filter { $0.cr8 >= 0 }
        XCTAssertGreaterThanOrEqual(rated.count, 300)
        let zero = try XCTUnwrap(rated.first { $0.cr8 == 0 })
        let eighth = try XCTUnwrap(rated.first { $0.cr8 == 1 })
        XCTAssertEqual(EncounterBuilder.roll(bestiary: pool, count: 2, totalCR8: 1,
                                            kept: [zero, eighth]), [zero, eighth])
        let pins = [zero, zero]
        let targets = EncounterBuilder.targets(bestiary: pool, count: 20, kept: pins)
        XCTAssertEqual(targets.first, 0)
        XCTAssertEqual(targets.last, 18 * 30 * 8)
        let first = try XCTUnwrap(EncounterBuilder.roll(bestiary: pool, count: 20, totalCR8: 1600, kept: pins))
        let second = try XCTUnwrap(EncounterBuilder.roll(bestiary: pool, count: 20, totalCR8: 1600,
                                                        kept: pins, previous: first))
        XCTAssertNotEqual(first.map(\.id).sorted(), second.map(\.id).sorted())
        for lineup in [first, second] {
            XCTAssertEqual(lineup.count, 20)
            XCTAssertEqual(Array(lineup.prefix(2)), pins)
            XCTAssertTrue(lineup.allSatisfy { $0.cr8 >= 0 })
            XCTAssertEqual(lineup.reduce(0) { $0 + $1.cr8 }, 1600)
        }
        XCTAssertNil(EncounterBuilder.roll(bestiary: pool, count: 20, totalCR8: 4801))
        XCTAssertNil(EncounterBuilder.roll(bestiary: pool, count: 20, totalCR8: .min))
    }
}
