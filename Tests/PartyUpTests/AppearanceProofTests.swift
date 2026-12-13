import AppKit
import SwiftUI
import XCTest
@testable import PartyUp

final class AppearanceProofTests: XCTestCase {
    @MainActor
    func testBundledWordmarkAndSampleHome() async throws {
        let image = try XCTUnwrap(PartyWordmark.image)
        XCTAssertTrue(image.isValid)
        XCTAssertEqual(image.size.width / image.size.height, 1317.0 / 213.0, accuracy: 0.001)
        let preview = PartyUp.Table.inkPreview()
        XCTAssertEqual(preview.screen, .home)
        XCTAssertFalse(preview.party.isEmpty)
        XCTAssertNotEqual(preview.store.url, PartyStore.local.url)
    }

    // PARTYUP_PROOFS="$PWD/build/variant-proofs" swift test --filter AppearanceProofTests
    @MainActor
    func testAppearanceProofs() async throws {
        guard let path = ProcessInfo.processInfo.environment["PARTYUP_PROOFS"], !path.isEmpty else {
            throw XCTSkip("Set PARTYUP_PROOFS to an output directory to render the sample screens.")
        }
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = NSApplication.shared
        print("Resolved faces:", Ink.headingFace ?? "system serif", Ink.nameFace ?? "system serif", Ink.bodyFace ?? "system", Ink.labelFace ?? "system bold")
        let isolated = FileManager.default.temporaryDirectory.appendingPathComponent("PartyUp-Proofs-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: isolated) }
        let library = try Library.load(directory: isolated)
        let example = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Examples/bell-hound.md")
        let hound = try BestiaryStore.readMonster(at: example)
        let priest = try XCTUnwrap(library.monsters.first { $0.id == "priest" })
        let warrior = try XCTUnwrap(library.monsters.first { $0.id == "bugbear-warrior" })
        let table = PartyUp.Table.inkPreview()
        let ids = ["priest", "dire-wolf", "dire-wolf", "ogre"]
        table.draft.picked = ids.compactMap { id in library.monsters.first { $0.id == id } }
        table.draft.rolls = ["priest": 18, "dire-wolf": 13, "ogre": 6]
        table.start(totals: [21, 15, 9])
        table.advance()
        table.advance()
        if let priest = table.combat?.order.first(where: { $0.monster?.id == "priest" }) {
            table.inspectedID = priest.id
            table.combat?.changeHP(id: priest.id, delta: -9)
        }
        if let wolf = table.combat?.order.first(where: { $0.monster?.id == "dire-wolf" }) {
            table.combat?.changeHP(id: wolf.id, delta: -14)
        }
        XCTAssertNotNil(table.combat)
        XCTAssertFalse(table.party.isEmpty)
        XCTAssertNotEqual(table.store.url, PartyStore.local.url)
        XCTAssertEqual(table.combat?.current.name, "Bramble")
        XCTAssertEqual(table.combat?.order.first { $0.id == table.inspectedID }?.monster?.id, "priest")

        @MainActor func screen(_ name: String) async throws {
            for (suffix, width, height) in [("", 1120, 760), ("-compact", 940, 605)] {
                try await render(PlayWindow(table: table, library: library),
                                 size: NSSize(width: CGFloat(width), height: CGFloat(height)),
                                 to: folder.appendingPathComponent(name + suffix + ".png"))
            }
        }

        try await screen("combat")
        table.advance()
        try await screen("monster-turn")
        table.end()
        try await screen("home")
        let builder = MonsterBuilder(library: library, draft: .constant(MonsterDraft(monster: hound)),
                                     origin: .blank, cancel: {}, onSave: { _ in })
        try await render(builder, size: NSSize(width: 900, height: 550),
                         to: folder.appendingPathComponent("monster-builder.png"))
        try library.add(hound)
        let menu = BestiarySheet(library: library, exampleURL: example)
        XCTAssertEqual(menu.example, hound)
        try await render(menu, size: NSSize(width: 900, height: 550),
                         to: folder.appendingPathComponent("bestiary.png"))
        // These fixed-size sheets fit the 940 × 605 minimum client area.
        @MainActor func compact<V: View>(_ view: V, _ name: String) async throws {
            try await render(view.frame(width: 940, height: 605).background(Ink.canvas),
                             size: NSSize(width: 940, height: 605),
                             to: folder.appendingPathComponent(name + ".png"))
        }
        for (name, query, id) in [("source-picker", "", hound.id), ("search", "priest", priest.id),
                                 ("no-match", "zzz-no-match", priest.id)] {
            let picker = MonsterSourcePicker(library: library, search: .constant(query), selection: .constant(id),
                                             back: {}, choose: { _ in })
            try await compact(picker, name)
        }
        var variant = library.variantDraft(from: priest)
        try await compact(MonsterBuilder(library: library, draft: .constant(variant), origin: .copy(priest.name),
                                         cancel: {}, onSave: { _ in }), "copy-editor")
        variant.name = "Keeper of the Ninth Bell"
        variant.hp = "53"
        variant.initiative = "+4"
        variant.tags = "bell tower, dusk"
        let keeper = try variant.makeMonster()
        try await compact(MonsterBuilder(library: library, draft: .constant(variant), origin: .copy(priest.name),
                                         cancel: {}, onSave: { _ in }), "edited-copy")
        try await render(MonsterCredits(entries: try XCTUnwrap(keeper.credits)), size: NSSize(width: 460, height: 390),
                         to: folder.appendingPathComponent("credits.png"))
        try library.add(keeper)
        let fresh = try Library.load(directory: isolated)
        XCTAssertTrue(fresh.myMonsters.contains(keeper))
        try await compact(BestiarySheet(library: fresh, exampleURL: example), "saved-copy")
        try await render(PartyEditor(table: table).inkTheme().background(Ink.canvas),
                         size: NSSize(width: 470, height: 500),
                         to: folder.appendingPathComponent("party-editor.png"))
        table.begin(.random, library: library)
        table.draft.picked = [priest, warrior]
        table.draft.pins = [0]
        try await screen("random")
        table.begin(.custom, library: library)
        table.draft.picked = [hound, warrior, warrior]
        try await screen("custom")
        table.prepare()
        table.draft.rolls = [hound.id: 16, warrior.id: 11]
        table.enterPartyTotal("14", at: 1)
        try await screen("initiative-before-roll")
        var dice = [15, 7].makeIterator()
        table.rollParty { dice.next() ?? 10 }
        try await screen("initiative")
        table.start(totals: try XCTUnwrap(table.partyTotals))
        try await screen("bell-hound")
        let spells = MonsterCard(monster: priest, name: priest.name, hp: priest.hp, initialTab: 1)
        try await render(spells.padding(18).background(Ink.canvas).inkTheme(),
                         size: NSSize(width: 550, height: 570),
                         to: folder.appendingPathComponent("spells.png"))
    }

    // Attach native controls to an AppKit backing store without ever showing the panel.
    @MainActor
    private func render<V: View>(_ view: V, size: NSSize, to url: URL) async throws {
        let rect = NSRect(origin: .zero, size: size)
        let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.sizingOptions = []
        host.frame = rect
        panel.contentView = host
        defer { panel.contentView = nil }
        host.layoutSubtreeIfNeeded()
        // Let SwiftUI mount scroll content and AppKit text fields before drawing.
        try await Task.sleep(nanoseconds: 50_000_000)
        host.layoutSubtreeIfNeeded()
        XCTAssertFalse(panel.isVisible)
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: url, options: .atomic)
    }
}
