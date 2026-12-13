import SwiftUI

struct InitiativeView: View {
    let table: Table
    @FocusState private var field: Int?
    @State private var orderingTies = false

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

    private func partyRow(_ i: Int, name: String) -> some View {
        let row = table.partyRolls[i]
        let member = row.member
        let total = Binding(get: { table.partyRolls[i].text }, set: { table.enterPartyTotal($0, at: i) })
        return HStack(spacing: 10) {
            Text(name).font(Ink.name()).lineLimit(2).help(name)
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
                .accessibilityLabel("\(name) initiative")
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
            .accessibilityLabel("Clear \(name) initiative")
        }
    }

    private func summonerPicker(_ group: Monster, copy: (index: Int, name: String)? = nil) -> some View {
        let index = copy?.index ?? 0
        // The lineup skips a suffix if another participant already uses it.
        let label = copy.map { "Copy \($0.name.dropFirst(group.displayName.count + 1))" } ?? "Acts after"
        let choice = Binding(
            get: { table.summoner(for: group, copy: index)?.id ?? .party(0) },
            set: { table.draft.assignSummoner($0, to: group.id, copy: copy?.index) }
        )
        return HStack {
            Text(label).font(Ink.info(14)).foregroundStyle(Ink.muted)
            Picker("Summoner for \(copy?.name ?? group.displayName)", selection: choice) {
                ForEach(table.summonerOptions) { slot in
                    Text(slot.name).tag(slot.id)
                }
            }.labelsHidden().pickerStyle(.menu).frame(maxWidth: .infinity)
            Text(table.sharedTotal(for: group, copy: index).map { String($0) } ?? "—")
                .font(Ink.label(15)).frame(width: 46, height: 26).pinkLabel()
        }
    }

    private func summonRow(_ group: Monster) -> some View {
        let count = table.draft.quantity(group)
        let separate = Binding(
            get: { table.draft.copySummoners[group.id] != nil },
            set: { split in
                if split {
                    table.draft.copySummoners[group.id] = [:]
                } else if let first = table.summoner(for: group) {
                    table.draft.assignSummoner(first.id, to: group.id)
                }
            }
        )
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(group.displayName).font(Ink.name())
                Text("× \(count)").font(Ink.info(14)).fixedSize()
                Spacer()
                if count > 1 {
                    Toggle("Per copy", isOn: separate).fixedSize()
                        .accessibilityLabel("Separate summoners for \(group.displayName)")
                        .help("Choose each summoner separately. Turn off to use the first copy’s summoner for all.")
                }
            }
            if count > 1 && separate.wrappedValue {
                let copies = table.initiativeSlots.filter { $0.monster?.id == group.id }
                ForEach(Array(copies.enumerated()), id: \.element.id) { i, slot in
                    summonerPicker(group, copy: (i, slot.name))
                }
            } else {
                summonerPicker(group)
            }
        }
    }

    @ViewBuilder private var creatureSection: some View {
        let groups = table.draft.groups
        let rolled = groups.filter { !$0.sharesInitiative }
        let shared = groups.filter(\.sharesInitiative)
        if !rolled.isEmpty {
            HStack {
                Heading("Creatures", 23)
                Spacer()
                Button { table.draft.rollInitiative() } label: { Label("Reroll", systemImage: "dice") }
                    .accessibilityLabel("Reroll creatures")
            }
            Text("One d20 per kind, plus its initiative modifier.").foregroundStyle(Ink.muted)
            ForEach(rolled) { m in
                let total = table.draft.rolls[m.id] ?? 0
                HStack {
                    Text(m.displayName).font(Ink.name())
                    Text("× \(table.draft.quantity(m))").font(Ink.info(14))
                    Spacer()
                    Text("\(total - m.initiative) \(m.initiative >= 0 ? "+" : "−") \(abs(m.initiative))")
                        .foregroundStyle(Ink.muted)
                    Text("\(total)").font(Ink.label(15)).frame(width: 46, height: 26).pinkLabel()
                }
            }
        }
        if !shared.isEmpty {
            Heading("Shared initiative", 23)
            Text("Each summon acts right after its summoner.")
                .foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
            ForEach(shared) { group in summonRow(group) }
        }
    }

    private func moveButton(_ turn: InitiativeTurn, earlier: Bool) -> some View {
        let action = "Move \(turn.leader.name) \(earlier ? "earlier" : "later") at \(turn.initiative)"
        return Button {
            table.moveTied(turn.id, at: turn.initiative, by: earlier ? -1 : 1)
        } label: {
            Image(systemName: earlier ? "arrow.up" : "arrow.down")
        }
        .accessibilityLabel(action).help(action)
    }

    private func turnRow(_ slot: InitiativeSlot, in turn: InitiativeTurn,
                         earlier: Bool = false, later: Bool = false) -> some View {
        HStack(spacing: 10) {
            Text("\(turn.initiative)").font(Ink.label(15))
                .frame(minWidth: 40, minHeight: 26).pinkLabel()
            if slot.sharesInitiative {
                Image(systemName: "arrow.turn.down.right").foregroundStyle(Ink.muted)
                    .accessibilityLabel("Follows \(turn.leader.name)")
            }
            Text(slot.name).font(Ink.name()).lineLimit(2).truncationMode(.middle).help(slot.name)
            Spacer(minLength: 0)
            Text(slot.monster.map { "\($0.hp) HP" } ?? "Party").foregroundStyle(Ink.muted).fixedSize()
            if orderingTies && (earlier || later) {
                HStack(spacing: 4) {
                    moveButton(turn, earlier: true).disabled(!earlier)
                    moveButton(turn, earlier: false).disabled(!later)
                }
            }
        }
    }

    private var turnOrder: some View {
        let turns = table.partyTotals.map { table.preview(totals: $0) } ?? []
        let hasTies = Set(turns.map(\.initiative)).count < turns.count
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Heading("Turn order", 23)
                Spacer()
                if hasTies {
                    Button(orderingTies ? "Done" : "Order ties") { orderingTies.toggle() }
                        .help("Move tied turns without changing any totals.")
                }
            }
            Ink.gap
            if turns.isEmpty {
                InkPlaceholder(title: "Waiting for rolls", systemImage: "list.number",
                               detail: "Enter totals or use Roll Party to preview the order.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(Array(turns.enumerated()), id: \.element.id) { i, turn in
                            VStack(spacing: 12) {
                                turnRow(turn.leader, in: turn,
                                        earlier: i > 0 && turns[i - 1].initiative == turn.initiative,
                                        later: i + 1 < turns.count && turns[i + 1].initiative == turn.initiative)
                                ForEach(turn.followers) { follower in turnRow(follower, in: turn) }
                            }
                        }
                    }
                }
                if hasTies {
                    Text("Players order tied party members. The DM settles other ties.")
                        .foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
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
                            let choices = table.summonerOptions
                            ForEach(table.partyRolls.indices, id: \.self) { i in
                                partyRow(i, name: choices[i].name).id(i)
                            }
                            Ink.gap
                            creatureSection
                        }.padding(22)
                    }
                    .onChange(of: field) { _, index in if let index { proxy.scrollTo(index) } }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).inkPanel()
                turnOrder.padding(22).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).inkPanel()
            }
        }.onAppear { field = table.partyRolls.firstIndex(where: \.isBlank) }
    }
}
