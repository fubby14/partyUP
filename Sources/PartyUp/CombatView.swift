import SwiftUI

struct CombatView: View {
    let table: Table
    @State private var confirming = false

    var body: some View {
        if let battle = table.combat {
            VStack(spacing: 18) {
                HStack(spacing: 16) {
                    Text("Round \(battle.round)").font(Ink.label(16))
                        .padding(.horizontal, 15).padding(.vertical, 9)
                        .pinkLabel()
                    VStack(alignment: .leading, spacing: 2) {
                        Eyebrow("Current turn")
                        Heading(battle.current.name, 28).lineLimit(1).help(battle.current.name)
                    }
                    Spacer()
                    Button("End Combat") { confirming = true }.controlSize(.large)
                    Button { table.advance() } label: {
                        HStack { Text("Next Turn"); Image(systemName: "arrow.right") }
                    }.prominent().keyboardShortcut(.rightArrow, modifiers: .command)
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
                .onChange(of: battle.current.id) { _, id in proxy.scrollTo(id) }
            }
            Ink.gap
            Text("Select a name to inspect. Click an HP bar to apply damage or healing.")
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
                HitPoints(member: member, maxHP: monster.hp, current: current) { delta in
                    table.combat?.changeHP(id: member.id, delta: delta)
                }
                .frame(width: 136)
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
    let change: (Int) -> Void
    @State private var showing = false
    @State private var amount = ""
    @FocusState private var focus: Bool
    var value: Int { Int(amount.trimmingCharacters(in: .whitespaces)) ?? 0 }

    var body: some View {
        Button {
            amount = ""
            showing = true
        } label: {
            VStack(spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("HP").font(Ink.label(12)).foregroundStyle(current ? Ink.onPink : Ink.muted)
                    Spacer()
                    Text("\(member.hp)").font(Ink.label(15))
                    Text("/ \(maxHP)").foregroundStyle(current ? Ink.onPink : Ink.muted)
                }.font(Ink.info(15)).foregroundStyle(current ? Ink.onPink : Ink.text)
                GeometryReader { box in
                    Rectangle().fill(current ? Ink.text.opacity(0.58) : Ink.track)
                    Rectangle().fill(current ? Ink.onPink : (member.hp * 2 <= maxHP ? Ink.warning : Ink.pink))
                        .frame(width: box.size.width * CGFloat(member.hp) / CGFloat(maxHP))
                }.frame(height: 9)
            }.padding(.vertical, 7).contentShape(Rectangle())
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
        change(healing ? value : -value)
        showing = false
    }
}
