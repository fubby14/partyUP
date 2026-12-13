import AppKit
import SwiftUI
import XCTest
@testable import PartyUp

final class CombatRepairTests: XCTestCase {
    private func encounter(copies: Int) -> Combat {
        let wolf = Monster(id: "wolf", name: "Wolf", kind: "Beast", cr8: 1, ac: 10, hp: 22,
                           initiative: 2, speed: "30 ft.", abilities: Array(repeating: 10, count: 6),
                           details: [], traits: [], actions: [], spells: [], page: 0)
        return Combat(party: ["A", "B"], totals: [21, 19],
                      monsters: Array(repeating: wolf, count: copies), rolls: ["wolf": 12])
    }

    func testPreviousTurnPreservesHPUndoAndInspectsOnlyMonsterTurns() {
        let table = PartyUp.Table.inkPreview()
        let battle = encounter(copies: 2)
        let first = battle.order[2], last = battle.order[3]
        table.combat = battle
        table.inspectedID = first.id
        table.combat?.setHP(id: first.id, to: 0)
        for _ in battle.order { table.advance() }
        XCTAssertEqual(table.combat?.round, 2)
        XCTAssertEqual(table.combat?.current.id, battle.current.id)
        table.inspectedID = first.id
        table.previousTurn()
        XCTAssertEqual(table.combat?.round, 1)
        XCTAssertEqual(table.combat?.current.id, last.id)
        XCTAssertEqual(table.inspectedID, last.id)
        table.previousTurn()
        XCTAssertEqual(table.combat?.current.id, first.id)
        XCTAssertEqual(table.combat?.current.hp, 0)
        XCTAssertEqual(table.inspectedID, first.id)
        table.previousTurn()
        XCTAssertEqual(table.combat?.current.id, battle.order[1].id)
        XCTAssertEqual(table.inspectedID, first.id)
        table.previousTurn()
        XCTAssertEqual(table.combat?.canGoBack, false)
        table.previousTurn()
        XCTAssertEqual(table.combat?.round, 1)
        XCTAssertEqual(table.combat?.current.id, battle.current.id)
        XCTAssertEqual(table.combat?.order[2].hp, 0)
        table.combat?.undoHP()
        XCTAssertEqual(table.combat?.order, battle.order)
        XCTAssertEqual(table.combat?.canUndo, false)
    }

    @MainActor
    func testNativeTurnShortcutsAndScrollingReleaseTheFocusedSlider() async throws {
        _ = NSApplication.shared
        let table = PartyUp.Table.inkPreview()
        let battle = encounter(copies: 12)
        table.combat = battle
        let target = battle.order[3]
        let rect = NSRect(x: 0, y: 0, width: 940, height: 605)
        let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        let host = NSHostingView(rootView: CombatView(table: table).inkTheme()
            .frame(width: rect.width, height: rect.height))
        panel.contentView = host
        defer { panel.contentView = nil }
        func settle() async throws {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(nanoseconds: 50_000_000)
            host.layoutSubtreeIfNeeded()
            XCTAssertFalse(panel.isVisible)
        }
        func findSlider(_ view: NSView) -> HPSlider.Control? {
            if let control = view as? HPSlider.Control, control.accessibilityLabel() == "HP for \(target.name)" {
                return control
            }
            return view.subviews.compactMap(findSlider).first
        }
        func arrow(left: Bool, command: Bool = false) throws -> NSEvent {
            let character = left ? "\u{f702}" : "\u{f703}"
            let flags: NSEvent.ModifierFlags = command ? [.command, .numericPad, .function] : [.numericPad, .function]
            return try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
                characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: left ? 123 : 124))
        }
        try await settle()
        let slider = try XCTUnwrap(findSlider(host))
        let right = try arrow(left: false)
        let clip = try XCTUnwrap(slider.enclosingScrollView?.contentView)
        let origin = clip.bounds.origin
        let frame = slider.convert(slider.bounds, to: clip)
        XCTAssertTrue(clip.bounds.contains(frame))
        XCTAssertTrue(panel.makeFirstResponder(slider))
        panel.sendEvent(try arrow(left: true))
        try await settle()
        XCTAssertEqual(table.combat?.order[3].hp, 21)

        // At the very beginning, a disabled Previous Turn must not turn
        // into an AppKit slider adjustment when the control has focus.
        let previous = try arrow(left: true, command: true)
        if !panel.performKeyEquivalent(with: previous) { panel.sendEvent(previous) }
        XCTAssertEqual(table.combat?.current.id, battle.current.id)
        XCTAssertEqual(table.combat?.round, 1)
        XCTAssertEqual(table.combat?.order[3].hp, 21)

        // Both turns belong to PCs. The focused monster never becomes current.
        for left in [false, true] {
            XCTAssertTrue(panel.makeFirstResponder(slider))
            XCTAssertTrue(panel.performKeyEquivalent(with: try arrow(left: left, command: true)))
            panel.sendEvent(right)
            try await settle()
            XCTAssertEqual(table.combat?.current.id, battle.order[left ? 0 : 1].id)
            XCTAssertFalse(panel.firstResponder === slider)
            XCTAssertEqual(table.combat?.order[3].hp, 21)
        }
        // A clipped slider cannot retain editing focus, even if scrolled back.
        for y in [frame.midY, frame.maxY + 8] {
            XCTAssertTrue(panel.makeFirstResponder(slider))
            clip.scroll(to: NSPoint(x: origin.x, y: y))
            try await settle()
            XCTAssertFalse(slider.visibleRect.contains(slider.bounds))
            XCTAssertEqual(slider.visibleRect.intersects(slider.bounds), y == frame.midY)
            XCTAssertFalse(panel.firstResponder === slider)
            panel.sendEvent(right)
            slider.keyDown(with: right)
            clip.scroll(to: origin)
            try await settle()
            panel.sendEvent(right)
            XCTAssertEqual(table.combat?.order[3].hp, 21)
        }
        XCTAssertTrue(panel.makeFirstResponder(slider))
        panel.sendEvent(right)
        XCTAssertEqual(table.combat?.order[3].hp, 22)
    }
}
