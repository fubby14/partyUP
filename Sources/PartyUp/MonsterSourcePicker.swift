import SwiftUI

struct MonsterSourcePicker: View {
    let library: Library
    @Binding var search: String
    @Binding var selection: String?
    let back: () -> Void
    let choose: (Monster) -> Void
    @FocusState private var searching: Bool

    var body: some View {
        let results = library.monsters.filter { $0.matches(search) }
        // Resolve the card and both ways to choose from the same filtered list.
        let current = results.first { $0.id == selection } ?? results.first
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Heading("Start from an Existing Monster", 26)
                Spacer()
                Button("Back", action: back).keyboardShortcut(.cancelAction)
                Button("Use This Monster") {
                    if let current { choose(current) }
                }
                .prominent().keyboardShortcut(.return, modifiers: .command)
                .disabled(current == nil)
            }
            HStack(alignment: .top, spacing: 14) {
                browser(results, current: current)
                    .padding(14).frame(width: 403).inkPanel()
                if let current {
                    MonsterCard(monster: current, name: current.name, hp: current.hp)
                        .id(current.id)
                } else {
                    InkPlaceholder(title: "No matching monsters", systemImage: "magnifyingglass",
                                   detail: "Try a different name, kind or tag, or clear the search.")
                        .inkPanel()
                }
            }
            Text("You’ll edit a copy. The original stays in your bestiary.")
                .foregroundStyle(Ink.muted).font(Ink.info(14))
        }
        .onAppear { searching = true }
        .padding(18).frame(width: 900, height: 550)
        .background(Ink.canvas).inkTheme()
    }

    private func browser(_ results: [Monster], current: Monster?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                TextField("Search by name, kind, tag or ID", text: $search)
                    .textFieldStyle(.roundedBorder).controlSize(.large)
                    .accessibilityLabel("Search monsters")
                    .focused($searching)
                    .onSubmit { if let current { choose(current) } }
                    .onKeyPress(.upArrow) { move(-1, in: results, from: current) }
                    .onKeyPress(.downArrow) { move(1, in: results, from: current) }
                if !search.isEmpty {
                    Button {
                        search = ""
                        searching = true
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Ink.muted)
                    }
                    .buttonStyle(.plain).accessibilityLabel("Clear search").help("Clear search")
                }
            }
            Eyebrow(results.count == 1 ? "1 monster" : "\(results.count) monsters")
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(results) { monster in
                            row(monster, selected: monster.id == current?.id)
                        }
                    }.padding(.trailing, 4)
                }
                .onChange(of: current?.id, initial: true) { _, id in
                    if selection != id { selection = id }
                    if let id { proxy.scrollTo(id) }
                }
                .onChange(of: search) { _, _ in
                    // Clearing a filter can move the same selection far down the list.
                    if let current { proxy.scrollTo(current.id) }
                }
            }
        }
    }

    private func move(_ offset: Int, in results: [Monster], from current: Monster?) -> KeyPress.Result {
        guard let index = results.firstIndex(where: { $0.id == current?.id }) else { return .ignored }
        if results.indices.contains(index + offset) { selection = results[index + offset].id }
        return .handled
    }

    private func row(_ monster: Monster, selected: Bool) -> some View {
        let source = monster.isPersonal ? "My monsters" : "SRD"
        return Button {
            selection = monster.id
        } label: {
            HStack(spacing: 12) {
                Text("CR \(CR.label(monster.cr8))").font(Ink.label(13))
                    .frame(minWidth: 57, minHeight: 26)
                    .foregroundStyle(selected ? Ink.pink : Ink.text)
                    .background(selected ? Ink.canvas : Ink.control, in: RoundedRectangle(cornerRadius: 5))
                VStack(alignment: .leading, spacing: 4) {
                    Text(monster.name).font(Ink.name()).lineLimit(2)
                        .foregroundStyle(selected ? Ink.onPink : Ink.text)
                    Text("\(source) · AC \(monster.ac) · \(monster.hp) HP")
                        .font(Ink.info(14)).foregroundStyle(selected ? Ink.onPink : Ink.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(selected ? Ink.pink : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help("\(monster.name) · \(monster.kind) · \(monster.id)")
    }
}
