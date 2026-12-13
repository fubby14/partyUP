import SwiftUI

struct CombatView: View {
    let table: Table
    @State private var confirming = false
    @State private var sliderFocus = HPSlider.Focus()

    var body: some View {
        if let battle = table.combat {
            VStack(spacing: 18) {
                HStack(spacing: 16) {
                    Text("Round \(battle.round)").font(Ink.label(16))
                        .padding(.horizontal, 15).padding(.vertical, 9)
                        .pinkLabel()
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Eyebrow("Current turn")
                            if battle.current.monster != nil && battle.current.hp == 0 {
                                Text("0 HP").font(Ink.label(12))
                                    .padding(.horizontal, 6).padding(.vertical, 2).pinkLabel()
                            }
                        }.frame(height: 16)
                        Heading(battle.current.name, 28).lineLimit(1).help(battle.current.name)
                    }
                    Spacer()
                    Button("End Combat") { confirming = true }.controlSize(.large)
                    Button {
                        sliderFocus.clear()
                        table.previousTurn()
                    } label: {
                        HStack { Image(systemName: "arrow.left"); Text("Previous Turn") }
                    }.controlSize(.large).keyboardShortcut(.leftArrow, modifiers: .command)
                        .disabled(!battle.canGoBack).help("Previous turn (⌘←)")
                    Button {
                        sliderFocus.clear()
                        table.advance()
                    } label: {
                        HStack { Text("Next Turn"); Image(systemName: "arrow.right") }
                    }.prominent().keyboardShortcut(.rightArrow, modifiers: .command).help("Next turn (⌘→)")
                }
                HStack(alignment: .top, spacing: 18) {
                    tracker(battle)
                    if let inspected = battle.order.first(where: { $0.id == table.inspectedID }),
                       let monster = inspected.monster {
                        MonsterCard(monster: monster, name: inspected.name, hp: inspected.hp)
                            .id(inspected.id)
                    }
                }
            }
            .alert("End combat?", isPresented: $confirming) {
                Button("End Combat", role: .destructive) { table.end() }
                Button("Cancel", role: .cancel) {}
            } message: { Text("The party will stay saved. This encounter and its HP changes will be cleared.") }
        }
    }

    private func tracker(_ battle: Combat) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Heading("Initiative", 24)
                Spacer()
                Button { table.combat?.undoHP() } label: {
                    Label("Undo HP", systemImage: "arrow.uturn.backward")
                }.disabled(!battle.canUndo).help("Undo the latest HP change (⌘Z)")
            }
            Ink.gap
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(battle.order) { member in
                            row(member, current: member.id == battle.current.id).id(member.id)
                        }
                    }.padding(.trailing, 4)
                }
                .onChange(of: battle.current.id) { _, id in
                    sliderFocus.clear()
                    proxy.scrollTo(id)
                }
            }
            Ink.gap
            Text("Select a name to inspect. Drag HP or click ± for damage and healing.")
                .font(Ink.info(14)).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(18).frame(minWidth: 436, maxWidth: .infinity, maxHeight: .infinity).inkPanel()
    }

    private func row(_ member: Combatant, current: Bool) -> some View {
        let inspecting = member.id == table.inspectedID
        return HStack(spacing: 8) {
            Image(systemName: "arrowtriangle.right.fill").font(.system(size: 12)).foregroundStyle(Ink.onPink)
                .opacity(current ? 1 : 0).frame(width: 12)
                .accessibilityHidden(!current).accessibilityLabel("Current turn")
            Text("\(member.initiative)").font(Ink.label(16))
                .frame(minWidth: 28)
            if let monster = member.monster {
                Button { table.inspectedID = member.id } label: {
                    HStack(spacing: 5) {
                        Text(member.name).strikethrough(member.hp == 0).lineLimit(2)
                        if inspecting {
                            Image(systemName: "book.fill").font(.system(size: 12))
                                .frame(width: 23, height: 20).pinkLabel()
                        }
                        Spacer(minLength: 0)
                    }.frame(maxHeight: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Inspect \(member.name)").accessibilityLabel("Inspect \(member.name)")
                HitPoints(member: member, maxHP: monster.hp, current: current, sliderFocus: sliderFocus, setHP: { value, drag in
                    table.combat?.setHP(id: member.id, to: value, dragID: drag)
                }) { delta in
                    table.combat?.changeHP(id: member.id, delta: delta)
                }
                // Reserve the widest result once, including five-digit custom HP.
                // Showing or clearing a change never resizes the control.
                .frame(width: monster.hp >= 10_000 ? 174 : monster.hp >= 1_000 ? 152 : 136)
            } else {
                Text(member.name).lineLimit(2).help(member.name)
                Spacer()
                Text("Party").foregroundStyle(current ? Ink.onPink : Ink.muted).font(Ink.info(14))
            }
        }
        .font(current ? Ink.title(19) : Ink.name(18))
        .foregroundStyle(current ? Ink.onPink : Ink.text)
        .padding(.horizontal, 10).frame(minHeight: 58)
        .background(current ? Ink.pink : (inspecting ? Ink.inspected : .clear), in: RoundedRectangle(cornerRadius: 9))
    }
}

private struct HitPoints: View {
    let member: Combatant
    let maxHP: Int
    let current: Bool
    let sliderFocus: HPSlider.Focus
    let setHP: (Int, UUID?) -> Void
    let change: (Int) -> Void
    private struct Result: Identifiable {
        let id = UUID()
        let delta: Int
        let hp: Int
        var fading = false
    }
    @State private var result: Result?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showing = false
    @State private var amount = ""
    @FocusState private var focus: Bool
    var value: Int { Int(amount.trimmingCharacters(in: .whitespaces)) ?? 0 }

    var body: some View {
        VStack(spacing: 1) {
            exactEntry
            HPSlider(name: member.name, hp: member.hp, maximum: maxHP, current: current, focus: sliderFocus,
                     committed: showResult, update: setHP)
                .frame(height: 21)
                .help("Drag to set HP, or use the arrow keys to adjust one point.")
        }
        .onChange(of: member.hp) { _, hp in
            if let result, result.hp != hp { self.result = nil }
        }
        .onChange(of: current) { _, _ in result = nil }
    }

    private func showResult(from start: Int, to end: Int) {
        guard start != end else { return }
        result = Result(delta: end - start, hp: end)
    }

    private func deltaLabel(_ result: Result) -> some View {
        Text(verbatim: signed(result.delta).replacingOccurrences(of: "-", with: "−"))
            .font(Ink.label(13)).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(current ? Ink.pink : Ink.onPink)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(current ? Ink.onPink : Ink.pink, in: Capsule())
            .inkStamp().allowsHitTesting(false).accessibilityHidden(true)
            .opacity(result.fading ? 0 : 1)
            .task {
                do { try await Task.sleep(for: .seconds(InkMotion.resultSeconds)) }
                catch { return }
                guard self.result?.id == result.id else { return }
                // Finish fading before restoring the HP label in this same space.
                if reduceMotion { self.result = nil; return }
                withAnimation(.easeOut(duration: InkMotion.duration * 0.4), completionCriteria: .removed) {
                    self.result?.fading = true
                } completion: {
                    if self.result?.id == result.id { self.result = nil }
                }
            }
            .id(result.id)
    }

    private var exactEntry: some View {
        Button {
            amount = ""
            showing = true
        } label: {
            HStack(spacing: 4) {
                if current && member.hp == 0 {
                    Text("0 HP").font(Ink.label(13)).foregroundStyle(Ink.pink)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Ink.onPink, in: RoundedRectangle(cornerRadius: 5))
                    Spacer(minLength: 0)
                    if let result {
                        deltaLabel(result)
                    } else {
                        Text(verbatim: "of \(maxHP)").font(Ink.label(13)).lineLimit(1)
                    }
                } else {
                    if let result {
                        deltaLabel(result)
                    } else {
                        Text("HP").font(Ink.label(12)).foregroundStyle(current ? Ink.onPink : Ink.muted)
                    }
                    Spacer(minLength: 1)
                    Text(verbatim: "\(member.hp)/\(maxHP)").font(Ink.label(15))
                        .lineLimit(1).minimumScaleFactor(0.65).foregroundStyle(current ? Ink.onPink : Ink.text)
                }
                Image(systemName: "plusminus").font(.system(size: 12, weight: .bold))
                    .frame(width: 24, height: 22)
                    .foregroundStyle(current ? Ink.pink : Ink.text)
                    .background(current ? Ink.onPink : Ink.control, in: RoundedRectangle(cornerRadius: 5))
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("Change HP for \(member.name)")
        .accessibilityValue("\(member.hp) of \(maxHP)")
        .help("Damage or heal \(member.name)")
        .popover(isPresented: $showing) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(member.name).font(Ink.name(18))
                    Spacer()
                    Text("\(member.hp)/\(maxHP) HP").foregroundStyle(Ink.muted)
                }
                TextField("Amount", text: $amount).focused($focus).controlSize(.large)
                    .onSubmit { apply(healing: false) }
                HStack {
                    Button("Heal") { apply(healing: true) }.disabled(value < 1 || member.hp == maxHP)
                    Spacer()
                    Button("Damage ↵") { apply(healing: false) }
                        .prominent().disabled(value < 1 || member.hp == 0)
                }
            }
            .frame(width: 274).padding(16).background(Ink.canvas).inkTheme()
            .onAppear { focus = true }
        }
    }

    func apply(healing: Bool) {
        guard value > 0, healing ? member.hp < maxHP : member.hp > 0 else { return }
        let delta = healing ? min(value, maxHP - member.hp) : -min(value, member.hp)
        change(delta)
        showResult(from: member.hp, to: member.hp + delta)
        showing = false
    }
}

// Each press carries one undo ID. Handle the individual events so SwiftUI
// can refresh the row and the open card between pointer samples.
struct HPSlider: NSViewRepresentable {
    let name: String
    let hp: Int
    let maximum: Int
    let current: Bool
    var focus: Focus?
    var committed: ((Int, Int) -> Void)?
    let update: (Int, UUID?) -> Void

    // Clear the responder in the same event as a turn shortcut. The next
    // arrow can arrive before SwiftUI redraws, even on a different PC's turn.
    final class Focus {
        weak var slider: Control?
        @MainActor func clear() { slider?.releaseFocus() }
    }

    func makeNSView(context: Context) -> Control {
        let slider = Control(frame: NSRect(x: 0, y: 0, width: 136, height: 21))
        slider.cell = HealthTrack()
        slider.isVertical = false
        slider.isContinuous = true
        slider.numberOfTickMarks = 0
        slider.controlSize = .small
        slider.minValue = 0
        slider.target = slider
        slider.action = #selector(Control.changed)
        return slider
    }

    func updateNSView(_ slider: Control, context: Context) {
        slider.focus = focus
        slider.committed = committed
        slider.update = update
        slider.maxValue = Double(maximum)
        slider.doubleValue = Double(hp)
        slider.currentTurn = current
        slider.needsDisplay = true
        slider.setAccessibilityLabel("HP for \(name)")
        slider.setAccessibilityValueDescription("\(hp) of \(maximum) hit points")
    }

    // Keep the HP fill legible when AppKit desaturates inactive sliders.
    // AppKit still draws the knob and keyboard focus.
    private final class HealthTrack: NSSliderCell {
        override func drawBar(inside rect: NSRect, flipped: Bool) {
            let current = (controlView as? Control)?.currentTurn == true
            let knob = knobRect(flipped: flipped)
            let bar = NSRect(x: rect.minX, y: knob.midY - 4, width: rect.width, height: 8)
            NSColor(current ? Ink.text.opacity(0.58) : Ink.track).setFill()
            NSBezierPath(roundedRect: bar, xRadius: 4, yRadius: 4).fill()
            guard doubleValue > minValue else { return }
            var fill = bar
            if doubleValue < maxValue { fill.size.width = max(0, knob.midX - bar.minX) }
            NSColor(current ? Ink.onPink : (doubleValue * 2 <= maxValue ? Ink.warning : Ink.pink)).setFill()
            NSBezierPath(roundedRect: fill, xRadius: 4, yRadius: 4).fill()
        }
    }

    final class Control: NSSlider {
        var currentTurn = false
        weak var focus: Focus?
        var update: ((Int, UUID?) -> Void)?
        var committed: ((Int, Int) -> Void)?
        private var dragID: UUID?
        private var dragStart = 0
        private var grabOffset: CGFloat = 0

        // A slider can belong to any monster, including one whose turn
        // hasn't started. Keep arrow editing local to this turn and viewport.
        fileprivate func releaseFocus() {
            if let window, window.firstResponder === self {
                window.makeFirstResponder(nil)
            }
        }

        override func becomeFirstResponder() -> Bool {
            guard super.becomeFirstResponder() else { return false }
            focus?.slider = self
            if let clip = enclosingScrollView?.contentView {
                NotificationCenter.default.addObserver(self, selector: #selector(checkVisibility),
                    name: NSView.boundsDidChangeNotification, object: clip)
            }
            return true
        }

        override func resignFirstResponder() -> Bool {
            guard super.resignFirstResponder() else { return false }
            if focus?.slider === self { focus?.slider = nil }
            if let clip = enclosingScrollView?.contentView {
                NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: clip)
            }
            return true
        }

        @objc private func checkVisibility() {
            if !visibleRect.contains(bounds) { releaseFocus() }
        }

        override func mouseDown(with event: NSEvent) {
            guard isEnabled, let cell = cell as? NSSliderCell else { return }
            window?.makeFirstResponder(self)
            dragID = UUID()
            dragStart = Int(doubleValue)
            let point = convert(event.locationInWindow, from: nil)
            let knob = cell.knobRect(flipped: isFlipped)
            // Grabbing the edge of the thumb must not change a high-HP
            // monster by several points until the pointer actually moves.
            if (knob.minX...knob.maxX).contains(point.x) {
                grabOffset = point.x - knob.midX
            } else {
                grabOffset = 0
                mouseDragged(with: event)
            }
        }

        override func mouseDragged(with event: NSEvent) {
            guard let dragID, let cell = cell as? NSSliderCell else { return }
            let inset = cell.knobRect(flipped: isFlipped).width / 2
            let x = convert(event.locationInWindow, from: nil).x - grabOffset
            let fraction = min(1, max(0, (x - inset) / max(1, bounds.width - 2 * inset)))
            let next = (minValue + fraction * (maxValue - minValue)).rounded()
            if doubleValue != next {
                doubleValue = next
                update?(Int(next), dragID)
            }
        }

        override func mouseUp(with event: NSEvent) {
            guard dragID != nil else { return }
            dragID = nil
            let end = Int(doubleValue)
            if end != dragStart { committed?(dragStart, end) }
        }

        @objc func changed() {
            doubleValue = doubleValue.rounded()
            update?(Int(doubleValue), nil)
        }

        private func adjust(by delta: Double) -> Bool {
            let next = min(maxValue, max(minValue, doubleValue + delta))
            guard next != doubleValue else { return false }
            doubleValue = next
            changed()
            return true
        }

        override func keyDown(with event: NSEvent) {
            if let window, window.firstResponder !== self || !visibleRect.contains(bounds) {
                releaseFocus()
                return
            }
            if event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
                switch event.specialKey {
                case .leftArrow, .downArrow: _ = adjust(by: -1); return
                case .rightArrow, .upArrow: _ = adjust(by: 1); return
                default: break
                }
            }
            super.keyDown(with: event)
        }

        override func accessibilityPerformIncrement() -> Bool { adjust(by: 1) }
        override func accessibilityPerformDecrement() -> Bool { adjust(by: -1) }
    }
}
