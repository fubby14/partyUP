import AppKit
import SwiftUI
import XCTest
@testable import PartyUp

final class HPSliderTests: XCTestCase {
    private func encounter() -> Combat {
        let creature = Monster(id: "test", name: "Test", kind: "Fey", cr8: 1, ac: 10, hp: 40,
                               initiative: 2, speed: "30 ft.", abilities: Array(repeating: 10, count: 6),
                               details: [], traits: [], actions: [], spells: [], page: 0)
        return Combat(party: ["P"], totals: [20], monsters: [creature, creature], rolls: ["test": 7])
    }

    func testDragClampsLiveHPAndUndoesAllSamplesTogether() {
        var battle = encounter()
        let actor = battle.order[1]
        let drag = UUID()
        battle.setHP(id: actor.id, to: .max, dragID: drag)
        XCTAssertFalse(battle.canUndo)
        for value in [38, 17, 19, 4, 0, Int.min] {
            battle.setHP(id: actor.id, to: value, dragID: drag)
            XCTAssertEqual(battle.order.map(\.hp), [0, max(0, value), 40])
        }
        XCTAssertTrue(battle.canUndo)
        battle.undoHP()
        XCTAssertEqual(battle.order[1], actor)
        XCTAssertFalse(battle.canUndo)
    }

    func testReturningToStartCancelsJustThatDrag() {
        var battle = encounter()
        let id = battle.order[1].id
        battle.changeHP(id: id, delta: -9)
        let drag = UUID()
        for value in [7, 0, 31, 34, 31] {
            battle.setHP(id: id, to: value, dragID: drag)
        }
        XCTAssertEqual(battle.order[1].hp, 31)
        battle.undoHP()
        XCTAssertEqual(battle.order[1].hp, 40)
        XCTAssertFalse(battle.canUndo)
    }

    func testSeparateDragsAndExactEntryUndoIndependentlyAcrossTurns() {
        var battle = encounter()
        let id = battle.order[2].id
        let first = UUID(), second = UUID()
        battle.setHP(id: id, to: -5, dragID: first)
        battle.setHP(id: id, to: 22, dragID: second)
        battle.setHP(id: id, to: .max, dragID: second)
        battle.changeHP(id: id, delta: -10)
        battle.changeHP(id: id, delta: 6)
        XCTAssertEqual(battle.order[2].hp, 36)
        battle.nextTurn()
        for expected in [30, 40, 0, 40] {
            battle.undoHP()
            XCTAssertEqual(battle.order.map(\.hp), [0, 40, expected])
            XCTAssertEqual(battle.current.id, battle.order[1].id)
        }
        XCTAssertFalse(battle.canUndo)
    }

    func testNoPCChangesAndCopiesKeepIndependentSelectionAndHealth() {
        let table = Table.inkPreview()
        let initial = encounter()
        table.combat = initial
        table.inspectedID = initial.order[1].id
        let drag = UUID()
        table.combat?.setHP(id: initial.current.id, to: 25, dragID: drag)
        table.combat?.setHP(id: UUID(), to: 12, dragID: drag)
        XCTAssertEqual(table.combat?.canUndo, false)
        table.combat?.setHP(id: initial.order[1].id, to: 29, dragID: drag)
        table.combat?.setHP(id: initial.order[2].id, to: 8, dragID: drag)
        XCTAssertEqual(table.combat?.order.map(\.hp), [0, 29, 8])
        table.combat?.undoHP()
        XCTAssertEqual(table.combat?.order.map(\.hp), [0, 29, 40])
        XCTAssertEqual(table.combat?.current.id, initial.current.id)
        XCTAssertEqual(table.inspectedID, initial.order[1].id)
    }

    @MainActor
    func testMountedSliderTracksOneDragAndOneUndo() async throws {
        _ = NSApplication.shared
        var battle = encounter()
        let actor = battle.order[1]
        let before = battle.order
        var samples: [Int] = []
        var dragIDs = Set<UUID>()
        var deltas: [Int] = []
        let view = HPSlider(name: actor.name, hp: actor.hp, maximum: 40, current: false,
                            committed: { deltas.append($1 - $0) }) { hp, drag in
            samples.append(hp)
            if let drag { dragIDs.insert(drag) }
            battle.setHP(id: actor.id, to: hp, dragID: drag)
        }
        let host = NSHostingView(rootView: view.frame(width: 136, height: 21))
        let rect = NSRect(x: 0, y: 0, width: 136, height: 21)
        let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.contentView = host
        defer { panel.contentView = nil }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(nanoseconds: 50_000_000)
        host.layoutSubtreeIfNeeded()
        func mountedSlider(_ view: NSView) -> HPSlider.Control? {
            if let slider = view as? HPSlider.Control { return slider }
            return view.subviews.compactMap { mountedSlider($0) }.first
        }
        let slider = try XCTUnwrap(mountedSlider(host))
        XCTAssertFalse(panel.isVisible)
        XCTAssertTrue(slider.isContinuous)
        XCTAssertEqual(slider.doubleValue, 40)
        let start = ProcessInfo.processInfo.systemUptime
        func mouse(_ type: NSEvent.EventType, x: CGFloat, number: Int) throws -> NSEvent {
            let p = slider.convert(NSPoint(x: x, y: slider.bounds.midY), to: nil)
            return try XCTUnwrap(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                timestamp: start + 0.02 * Double(number), windowNumber: panel.windowNumber,
                context: nil, eventNumber: number, clickCount: 1, pressure: 1))
        }
        // Send events directly to this control, without using the system event queue.
        slider.mouseDown(with: try mouse(.leftMouseDown, x: 126, number: 1))
        XCTAssertEqual(battle.order, before)
        slider.mouseDragged(with: try mouse(.leftMouseDragged, x: 98, number: 2))
        slider.mouseDragged(with: try mouse(.leftMouseDragged, x: 55, number: 3))
        XCTAssertTrue((1..<40).contains(battle.order[1].hp))
        slider.mouseDragged(with: try mouse(.leftMouseDragged, x: -6, number: 4))
        XCTAssertTrue(deltas.isEmpty)
        slider.mouseUp(with: try mouse(.leftMouseUp, x: -6, number: 5))
        XCTAssertEqual(deltas, [-40])
        XCTAssertEqual(dragIDs.count, 1)
        XCTAssertGreaterThanOrEqual(samples.count, 3)
        XCTAssertEqual(battle.order.map(\.hp), [0, 0, 40])
        XCTAssertEqual(battle.current.id, before[0].id)
        battle.undoHP()
        XCTAssertEqual(battle.order, before)
        XCTAssertFalse(battle.canUndo)
        slider.doubleValue = 40
        slider.mouseDown(with: try mouse(.leftMouseDown, x: 68, number: 6))
        XCTAssertEqual(battle.order[1].hp, 20)
        slider.mouseDragged(with: try mouse(.leftMouseDragged, x: 156, number: 7))
        slider.mouseUp(with: try mouse(.leftMouseUp, x: 156, number: 8))
        XCTAssertEqual(deltas, [-40], "A drag back to the start produces no result.")
        XCTAssertEqual(dragIDs.count, 2)
        XCTAssertEqual(battle.order, before)
        XCTAssertFalse(battle.canUndo)
    }

    @MainActor
    func testNativeSliderRoundsAndAdjustsOnePointWithKeyboardAndAccessibility() async throws {
        _ = NSApplication.shared
        let slider = HPSlider.Control(frame: NSRect(x: 0, y: 0, width: 136, height: 21))
        slider.minValue = 0
        slider.maxValue = 40
        var values: [Int] = []
        slider.update = { value, drag in
            XCTAssertNil(drag)
            values.append(value)
        }
        slider.doubleValue = 38.6
        slider.changed()
        XCTAssertEqual(slider.doubleValue, 39)
        XCTAssertTrue(slider.accessibilityPerformIncrement())
        XCTAssertFalse(slider.accessibilityPerformIncrement())
        XCTAssertTrue(slider.accessibilityPerformDecrement())
        let left = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, characters: "\u{f702}",
            charactersIgnoringModifiers: "\u{f702}", isARepeat: false, keyCode: 123))
        slider.keyDown(with: left)
        XCTAssertEqual(values, [39, 40, 39, 38])
        slider.doubleValue = 0
        XCTAssertFalse(slider.accessibilityPerformDecrement())
    }
}
