import SwiftUI

private struct Member: Identifiable {
    let id = UUID()
    var name = ""
    var bonus = ""
    var valid: Bool { PartyMember.parseBonus(bonus) != nil }
}

struct PartyEditor: View {
    let table: Table
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: UUID?
    @State private var rows: [Member]
    @State private var saveError = ""

    init(table: Table) {
        self.table = table
        _rows = State(initialValue: table.partyRolls.isEmpty ? [Member()] : table.partyRolls.map {
            let member = $0.member
            return Member(name: member.name, bonus: member.bonus == 0 ? "" : signed(member.bonus))
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Heading(table.party.isEmpty ? "Create Party" : "Edit Party", 26)
            Text("Only names are required. Return adds another character.").foregroundStyle(Ink.muted)
            HStack {
                Eyebrow("Name")
                Spacer()
                Eyebrow("Initiative bonus")
            }.padding(.leading, 5).padding(.trailing, 32)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach($rows) { $row in
                            let id = row.id
                            HStack {
                                TextField("Character name", text: $row.name).font(Ink.name(18)).controlSize(.large)
                                    .focused($focus, equals: id).onSubmit { add() }
                                TextField("0", text: $row.bonus).font(Ink.info(15)).controlSize(.large)
                                    .multilineTextAlignment(.trailing).frame(width: 84)
                                    .foregroundStyle(row.valid ? Ink.text : Ink.warning)
                                    .accessibilityLabel("\(row.name) initiative bonus")
                                    .help("Optional. Enter a signed whole number such as +3 or -1.")
                                    .onSubmit { add() }
                                Button { rows.removeAll { $0.id == id } } label: {
                                    Image(systemName: "minus.circle").font(.system(size: 17)).foregroundStyle(Ink.text)
                                }.buttonStyle(.borderless).accessibilityLabel("Remove \(row.name)")
                            }.id(id)
                        }
                    }.padding(5)
                }.frame(height: 210)
                .onChange(of: focus) { _, value in
                    if let value { proxy.scrollTo(value) }
                }
            }
            Button { add() } label: { Label("Add Character", systemImage: "plus") }
            if rows.contains(where: { !$0.valid }) {
                Text("Use a whole number like +3 or −1, or leave the bonus blank.").foregroundStyle(Ink.warning)
            }
            if !saveError.isEmpty { Text(saveError).foregroundStyle(Ink.warning) }
            Ink.gap
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save Party") {
                    let members = rows.compactMap { row -> PartyMember? in
                        guard let bonus = PartyMember.parseBonus(row.bonus) else { return nil }
                        return PartyMember(name: row.name, bonus: bonus)
                    }
                    guard members.count == rows.count else { return }
                    do { try table.saveMembers(members); dismiss() }
                    catch { saveError = error.localizedDescription }
                }
                .prominent().keyboardShortcut("s", modifiers: .command)
                .disabled(rows.contains { !$0.valid })
                .disabled(table.party.isEmpty && rows.allSatisfy { $0.name.trimmingCharacters(in: .whitespaces).isEmpty })
            }
        }
        .padding(24).frame(width: 470).background(Ink.canvas).inkTheme()
        .onAppear { focus = rows.first?.id }
    }

    private func add() {
        if let empty = rows.first(where: { $0.name.trimmingCharacters(in: .whitespaces).isEmpty }) {
            focus = empty.id
        } else {
            let row = Member()
            rows.append(row)
            focus = row.id
        }
    }
}
