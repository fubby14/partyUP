import SwiftUI

struct InitiativeView: View {
    let table: Table
    @FocusState private var field: Int?

    private var partyHeader: some View {
        HStack {
            Heading("Party", 23)
            Spacer()
            if table.partyRolls.contains(where: { $0.die != nil }) {
                Button("Reroll Auto") {
                    field = nil
                    table.rollParty(reroll: true)
                }.help("Reroll only the automatic party totals. Keep manual entries and blanks.")
            }
            Button {
                field = nil
                table.rollParty()
            } label: {
                Label("Roll Party", systemImage: "dice")
            }
            .disabled(!table.partyRolls.contains(where: \.isBlank))
            .help("Roll a d20 plus the character’s bonus for each blank total.")
        }
    }

    private func partyRow(_ i: Int) -> some View {
        let row = table.partyRolls[i]
        let member = row.member
        let total = Binding(get: { table.partyRolls[i].text }, set: { table.enterPartyTotal($0, at: i) })
        return HStack(spacing: 10) {
            Text(member.name).font(Ink.name()).lineLimit(2).help(member.name)
            Spacer(minLength: 2)
            Group {
                if let die = row.die {
                    Label("\(die) \(member.bonus >= 0 ? "+" : "")\(member.bonus)", systemImage: "dice")
                } else if row.isBlank {
                    Text("Bonus \(signed(member.bonus))")
                } else if row.total == nil {
                    Text("Whole number").foregroundStyle(Ink.warning)
                } else {
                    Text("Manual")
                }
            }.font(Ink.info(14)).foregroundStyle(Ink.muted).fixedSize()
            TextField("Total", text: total).font(Ink.info(15))
                .accessibilityLabel("\(member.name) initiative")
                .multilineTextAlignment(.trailing).controlSize(.large).frame(width: 75)
                .focused($field, equals: i)
                .onSubmit { field = i + 1 < table.partyRolls.count ? i + 1 : nil }
            Button {
                table.enterPartyTotal("", at: i)
                field = i
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(Ink.muted)
            }
            .buttonStyle(.plain).disabled(row.isBlank).opacity(row.isBlank ? 0 : 1)
            .accessibilityLabel("Clear \(member.name) initiative")
        }
    }

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 16) {
                Button { table.screen = table.draft.mode } label: { Label("Back", systemImage: "chevron.left") }
                Heading("Initiative")
                Spacer()
                Button("Start Combat") {
                    if let totals = table.partyTotals { table.start(totals: totals) }
                }.prominent()
                    .keyboardShortcut(.return, modifiers: .command).disabled(table.partyTotals == nil)
            }
            HStack(alignment: .top, spacing: 18) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            partyHeader
                            Text("Enter totals and press Return, or roll the blanks. Manual totals stay put.")
                                .foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
                            ForEach(table.partyRolls.indices, id: \.self) { i in
                                partyRow(i).id(i)
                            }
                            Ink.gap
                            HStack {
                                Heading("Creatures", 23)
                                Spacer()
                                Button { table.draft.rollInitiative() } label: { Label("Reroll", systemImage: "dice") }
                                    .accessibilityLabel("Reroll creatures")
                            }
                            Text("One d20 per kind, plus its initiative modifier.").foregroundStyle(Ink.muted)
                            ForEach(table.draft.groups) { m in
                                let total = table.draft.rolls[m.id] ?? 0
                                HStack {
                                    Text(m.name).font(Ink.name())
                                    Text("× \(table.draft.quantity(m))").font(Ink.info(14))
                                    Spacer()
                                    Text("\(total - m.initiative) \(m.initiative >= 0 ? "+" : "−") \(abs(m.initiative))")
                                        .foregroundStyle(Ink.muted)
                                    Text("\(total)").font(Ink.label(15)).frame(width: 46, height: 26).pinkLabel()
                                }
                            }
                        }.padding(22)
                    }
                    .onChange(of: field) { _, index in if let index { proxy.scrollTo(index) } }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).inkPanel()
                VStack(alignment: .leading, spacing: 14) {
                    Heading("Turn order", 23)
                    Ink.gap
                    if let totals = table.partyTotals {
                        let battle = Combat(party: table.party, totals: totals,
                                            monsters: table.draft.picked, rolls: table.draft.rolls)
                        ScrollView {
                            VStack(spacing: 12) {
                                ForEach(battle.order) { member in
                                    HStack(spacing: 14) {
                                        Text("\(member.initiative)").font(Ink.label(15))
                                            .frame(minWidth: 40, minHeight: 26).pinkLabel()
                                        Text(member.name).font(Ink.name())
                                        Spacer()
                                        Text(member.monster == nil ? "Party" : "\(member.hp) HP").foregroundStyle(Ink.muted)
                                    }
                                }
                            }
                        }
                    } else {
                        InkPlaceholder(title: "Waiting for rolls", systemImage: "list.number",
                                       detail: "Enter totals or use Roll Party to preview the order.")
                    }
                    Text("Ties follow party order, then creature order.").foregroundStyle(Ink.muted)
                }.padding(22).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).inkPanel()
            }
        }.onAppear { field = table.partyRolls.firstIndex(where: \.isBlank) }
    }
}
