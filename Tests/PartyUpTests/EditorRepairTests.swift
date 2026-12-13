import AppKit
import SwiftUI
import XCTest
@testable import PartyUp

final class EditorRepairTests: XCTestCase {
    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("PartyUpBuilder-\(UUID())")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    // Use SwiftUI's retained shortcut action and AppKit's real field editor.
    // Inputs go directly to a hidden panel, never to the system event queue.
    private struct Editor: View {
        let library: Library
        @State var draft: MonsterDraft
        let origin: MonsterBuilder.Origin
        let cancel: () -> Void
        let save: (Monster) -> Void

        var body: some View {
            MonsterBuilder(library: library, draft: $draft, origin: origin, cancel: cancel, onSave: save)
        }
    }

    private struct Picker: View {
        let library: Library
        @State var search = "Dire Wolf"
        @Binding var rating: CRFilter
        @State var selection: String?
        let choose: (Monster) -> Void

        var body: some View {
            MonsterSourcePicker(library: library, search: $search, rating: $rating, selection: $selection,
                                back: { XCTFail() }, choose: choose)
        }
    }

    // Intercept the native confirmation request before it can show a dialog.
    @MainActor
    private final class Panel: NSPanel {
        var confirmations = 0
        override func beginSheet(_ sheet: NSWindow,
                                 completionHandler handler: ((NSApplication.ModalResponse) -> Void)? = nil) {
            confirmations += 1
            handler?(.cancel)
        }
    }

    @MainActor
    private final class Window {
        let panel: Panel

        init() {
            _ = NSApplication.shared
            panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 940, height: 605),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        }

        func mount<V: View>(_ view: V) async throws {
            panel.contentView = NSHostingView(rootView: view.frame(width: 940, height: 605))
            try await settle()
        }

        func settle() async throws {
            panel.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(nanoseconds: 60_000_000)
            panel.contentView?.layoutSubtreeIfNeeded()
            XCTAssertFalse(panel.isVisible)
        }

        func replace(_ old: String, with text: String) async throws {
            func field(in view: NSView) -> NSTextField? {
                if let field = view as? NSTextField, field.isEditable, field.stringValue == old { return field }
                return view.subviews.compactMap(field).first
            }
            let input = try XCTUnwrap(field(in: XCTUnwrap(panel.contentView)), old)
            XCTAssertTrue(panel.makeFirstResponder(input))
            let editor = try XCTUnwrap(input.currentEditor() as? NSTextView)
            editor.selectAll(nil)
            editor.insertText(text, replacementRange: editor.selectedRange())
            try await settle()
            XCTAssertEqual(editor.string, text)
        }

        func press(_ text: String, key: UInt16, flags: NSEvent.ModifierFlags = .command) throws -> Bool {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
                characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: key))
            return panel.performKeyEquivalent(with: event)
        }
    }

    @MainActor
    func testRatingMenuResolvesCurrentCardAndKeyboardAction() async throws {
        let library = try Library.load()
        let window = Window()
        defer { window.panel.contentView = nil }
        var chosen: Monster?
        @Bindable var draft = Draft()
        draft.catalogRating = .highFirst
        try await window.mount(Picker(library: library, search: "", rating: $draft.catalogRating,
                                      choose: { chosen = $0 }))
        XCTAssertTrue(try window.press("\r", key: 36))
        XCTAssertEqual(chosen?.name, "Tarrasque")
        draft.catalogRating = .only(4)
        try await window.settle()
        XCTAssertTrue(try window.press("\r", key: 36))
        XCTAssertEqual(chosen?.name, "Ape")
        try await window.replace("", with: "Tarrasque")
        chosen = nil
        _ = try window.press("\r", key: 36)
        XCTAssertNil(chosen)
        try await window.replace("Tarrasque", with: "")
        draft.catalogRating = .only(CR.unrated)
        try await window.settle()
        chosen = nil
        _ = try window.press("\r", key: 36)
        XCTAssertNil(chosen)
        draft.catalogRating = .lowFirst
        try await window.settle()
        XCTAssertTrue(try window.press("\r", key: 36))
        XCTAssertEqual(chosen?.cr8, 0)
    }

    @MainActor
    func testCommandReturnChoosesLiveSearchResultAndForm() async throws {
        let library = try Library.load()
        let window = Window()
        defer { window.panel.contentView = nil }
        var chosen: Monster?
        try await window.mount(Picker(library: library, rating: .constant(.lowFirst), choose: { chosen = $0 }))
        try await window.replace("Dire Wolf", with: "Priest Acolyte")
        XCTAssertTrue(try window.press("\r", key: 36))
        XCTAssertEqual(chosen?.id, "priest-acolyte")

        chosen = nil
        let form = try XCTUnwrap(library.specialForms.first { $0.id == "avatar-of-death" })
        try await window.mount(FormSetup(form: form, action: "Choose", cancel: { XCTFail() }, use: { chosen = $0 }))
        try await window.replace("", with: "82")
        try await window.replace("82", with: "88")
        XCTAssertTrue(try window.press("\r", key: 36))
        XCTAssertEqual(chosen?.hp, 44)
    }

    @MainActor
    func testSaveShortcutUsesLiveCopyAndEditsAcrossReload() async throws {
        let folder = try directory()
        let library = try Library.load(directory: folder)
        let priest = try XCTUnwrap(library.monsters.first { $0.id == "priest" })
        let window = Window()
        defer { window.panel.contentView = nil }
        var saved: Monster?
        try await window.mount(Editor(library: library, draft: library.variantDraft(from: priest),
                                      origin: .copy(priest.name), cancel: { XCTFail() }, save: { saved = $0 }))
        try await window.replace("Priest Copy", with: "Bog Vicar")
        XCTAssertTrue(try window.press("s", key: 1))
        let copy = try XCTUnwrap(saved)
        XCTAssertEqual(copy.name, "Bog Vicar")
        XCTAssertEqual(copy.id, "local/bog-vicar")

        saved = nil
        try await window.mount(Editor(library: library, draft: MonsterDraft(monster: copy),
                                      origin: .edit(copy), cancel: { XCTFail() }, save: { saved = $0 }))
        try await window.replace("2", with: "4")
        try await window.replace("38", with: "61")
        try await window.replace("0", with: "+4")
        XCTAssertTrue(try window.press("s", key: 1))
        let updated = try XCTUnwrap(saved)
        XCTAssertEqual([updated.hp, updated.cr8, updated.initiative], [61, 32, 4])
        XCTAssertEqual(updated.id, copy.id)
        XCTAssertEqual(try Library.load(directory: folder).myMonsters, [updated])
        XCTAssertTrue(updated.details.contains(Entry(name: "Hit points (printed)", text: "38 (7d8 + 7)")))
        XCTAssertTrue(updated.details.contains(Entry(name: "Challenge (printed)", text: "2 (XP 450; PB +2)")))
        XCTAssertEqual(updated.credits?.first, copy.credits?.first)
        let document = try BestiaryStore.document(for: updated)
        let markdown = String(decoding: document, as: UTF8.self)
        XCTAssertTrue(markdown.contains("### Hit points (printed)\n38 (7d8 + 7)"))
        XCTAssertTrue(markdown.contains("### Challenge (printed)\n2 (XP 450; PB +2)"))
        XCTAssertEqual(try MonsterMarkdown.parse(markdown), updated)
    }

    @MainActor
    func testSaveShortcutOnNewAndImportedMonstersRejectsInvalidEdits() async throws {
        let folder = try directory()
        let library = try Library.load(directory: folder)
        let window = Window()
        defer { window.panel.contentView = nil }
        var saved: Monster?
        try await window.mount(Editor(library: library, draft: MonsterDraft(), origin: .blank,
                                      cancel: { XCTFail() }, save: { saved = $0 }))
        try await window.replace("", with: "Moss Finch")
        XCTAssertTrue(try window.press("s", key: 1))
        let first = try XCTUnwrap(saved)
        XCTAssertEqual(first.name, "Moss Finch")

        var source = MonsterDraft()
        source.name = "Ember Moth"
        let imported = try MonsterMarkdown.parse(MonsterMarkdown.encode(source.makeMonster()))
        saved = nil
        try await window.mount(Editor(library: library, draft: MonsterDraft(monster: imported),
                                      origin: .file("moth.md"), cancel: { XCTFail() }, save: { saved = $0 }))
        try await window.replace("Ember Moth", with: "Cinder Moth")
        try await window.replace("1/2", with: "1/3")
        _ = try window.press("s", key: 1)
        XCTAssertNil(saved)
        XCTAssertEqual(try Library.load(directory: folder).myMonsters, [first])
        try await window.replace("1/3", with: "1/4")
        XCTAssertTrue(try window.press("s", key: 1))
        let second = try XCTUnwrap(saved)
        XCTAssertEqual(second.name, "Cinder Moth")
        XCTAssertEqual(second.id, imported.id)
        XCTAssertEqual(second.cr8, 2)
        let reopened = try Library.load(directory: folder)
        XCTAssertTrue(reopened.myMonsters.contains(first))
        XCTAssertTrue(reopened.myMonsters.contains(second))
    }

    @MainActor
    func testEscapeRequestsConfirmationOnlyForChangedDrafts() async throws {
        let library = try Library.load(directory: directory())
        let priest = try XCTUnwrap(library.monsters.first { $0.id == "priest" })
        let variant = library.variantDraft(from: priest)
        let copy = try variant.makeMonster()
        try library.add(copy)
        let window = Window()
        let cases: [(MonsterDraft, MonsterBuilder.Origin)] = [
            (MonsterDraft(), .blank), (MonsterDraft(monster: copy), .file("priest.md")),
            (variant, .copy(priest.name)), (MonsterDraft(monster: copy), .edit(copy))
        ]
        for (draft, origin) in cases {
            for change in [false, true] {
                var dismissed = false
                try await window.mount(Editor(library: library, draft: draft, origin: origin,
                                              cancel: { dismissed = true }, save: { _ in XCTFail() }))
                if change { try await window.replace(draft.name, with: "Unfinished") }
                let before = window.panel.confirmations
                XCTAssertTrue(try window.press("\u{1b}", key: 53, flags: []))
                try await window.settle()
                window.panel.contentView = nil
                XCTAssertEqual(window.panel.confirmations - before, change ? 1 : 0)
                XCTAssertEqual(dismissed, !change)
            }
        }
        XCTAssertEqual(library.myMonsters, [copy])
    }

    func testLegacyFileLabelsPrintedValuesInMemoryAndOnExportWithoutRewritingTheOriginal() throws {
        let folder = try directory()
        let library = try Library.load()
        let priest = try XCTUnwrap(library.monsters.first { $0.id == "priest" })
        let copy = try library.variantDraft(from: priest).makeMonster()
        let legacy = try MonsterMarkdown.encode(copy)
            .replacingOccurrences(of: "hp: 38\n", with: "hp: 61\n")
            .replacingOccurrences(of: "cr: \"2\"\n", with: "cr: \"4\"\n")
        let file = folder.appendingPathComponent("Vicar.md")
        try Data(legacy.utf8).write(to: file)
        let reopened = try Library.load(directory: folder)
        let recovered = try XCTUnwrap(reopened.myMonsters.first)
        XCTAssertEqual(recovered.credits, copy.credits)
        XCTAssertEqual(recovered.details.map(\.text), priest.details.map(\.text))
        XCTAssertEqual(recovered.details.filter { $0.name.hasSuffix("(printed)") }.count, 3)
        XCTAssertFalse(recovered.details.contains { ["Hit points", "Challenge"].contains($0.name) })
        let reviewed = try MonsterDraft(monster: recovered).makeMonster()
        XCTAssertEqual(reviewed, recovered)
        try reopened.update(reviewed, replacing: recovered)
        XCTAssertEqual(try Data(contentsOf: file), Data(legacy.utf8))
        let exported = try BestiaryStore.document(for: recovered)
        XCTAssertEqual(try MonsterMarkdown.parse(String(decoding: exported, as: UTF8.self)), recovered)
        let descendant = try reopened.variantDraft(from: recovered).makeMonster()
        XCTAssertEqual(descendant.details, recovered.details)
    }

    func testOnlyExactInheritedNotesAreLabeled() throws {
        let library = try Library.load()
        let priest = try XCTUnwrap(library.monsters.first { $0.id == "priest" })
        var draft = library.variantDraft(from: priest)
        draft.hp = "61"
        let hpOnly = try draft.makeMonster()
        XCTAssertTrue(hpOnly.details.contains { $0.name == "Challenge" })
        XCTAssertTrue(hpOnly.details.contains { $0.name == "Hit points (printed)" })
        draft.cr = "4"
        let custom = "38 (7d8 + 7) while asleep.\n\nGain 23 temporary HP at dawn."
        let index = try XCTUnwrap(draft.details.firstIndex { $0.name == "Hit points" })
        draft.details[index].text = custom
        let edited = try draft.makeMonster()
        XCTAssertTrue(edited.details.contains(Entry(name: "Hit points", text: custom)))
        XCTAssertTrue(edited.details.contains { $0.name == "Challenge (printed)" })
        XCTAssertEqual(try MonsterMarkdown.parse(MonsterMarkdown.encode(edited)), edited)

        var personal = MonsterDraft()
        personal.name = "Custom notes"
        personal.details = [.init(name: "Hit points", text: "38 (7d8 + 7)")]
        let original = try personal.makeMonster()
        let child = try library.variantDraft(from: original).makeMonster()
        XCTAssertEqual(child.details, original.details)
        XCTAssertEqual(try MonsterMarkdown.parse(MonsterMarkdown.encode(child)), child)
    }

    func testConfiguredFormKeepsSourceFormulasAlongsideCustomStats() throws {
        let library = try Library.load()
        let form = try XCTUnwrap(library.specialForms.first { $0.id == "draconic-spirit" })
        let source = try XCTUnwrap(form.resolve(level: 5, choice: "Cold", summonerHP: nil))
        var draft = library.variantDraft(from: source)
        draft.hp = "84"
        draft.cr = "7"
        draft.ac = "20"
        draft.initiative = "+2"
        let copy = try draft.makeMonster()
        for name in ["Hit points", "Challenge", "Armor Class", "Initiative"] {
            let text = try XCTUnwrap(source.details.first { $0.name == name }?.text)
            XCTAssertTrue(copy.details.contains(Entry(name: name + " (printed)", text: text)), name)
        }
        XCTAssertEqual(try MonsterMarkdown.parse(MonsterMarkdown.encode(copy)), copy)
    }
}
