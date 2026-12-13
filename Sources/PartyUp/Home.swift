import SwiftUI

struct PartyWordmark: View {
    static let image: NSImage? = {
        let resources = Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main : Bundle.module
        let url = resources.url(forResource: "party-up", withExtension: "svg", subdirectory: "Brand")
        return url.flatMap { NSImage(contentsOf: $0) }
    }()

    var body: some View {
        Group {
            if let image = Self.image {
                Image(nsImage: image).renderingMode(.template).resizable().foregroundStyle(Ink.text)
                    .scaledToFit().frame(width: Ink.wordmarkWidth)
            } else {
                Heading("Party Up", 42)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Party Up").accessibilityAddTraits(.isHeader)
    }
}

struct Home: View {
    let table: Table
    let library: Library
    @State private var editing = false
    @State private var bestiary = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer(minLength: 0)
            HStack(spacing: 16) {
                PartyWordmark()
                Spacer()
                Button { bestiary = true } label: {
                    Label("Add Monster to Bestiary", systemImage: "plus.circle.fill")
                }.controlSize(.large)
            }
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Heading("Your party", 24)
                    Spacer()
                    if table.readError == nil {
                        if table.party.isEmpty {
                            Button("Create Party") { editing = true }.prominent().keyboardShortcut(.defaultAction)
                        } else {
                            Button("View/Edit Party") { editing = true }.prominent()
                        }
                    }
                }
                Ink.gap
                if let problem = table.readError {
                    Text(problem).foregroundStyle(Ink.warning).textSelection(.enabled)
                } else if table.party.isEmpty {
                    Text("Add the characters’ names once. Your roster stays on this Mac between sessions.")
                        .font(Ink.info(15)).foregroundStyle(Ink.muted)
                        .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 14)], alignment: .leading, spacing: 14) {
                            ForEach(table.party.indices, id: \.self) { index in
                                HStack(spacing: 10) {
                                    Text(String(table.party[index].prefix(1)).uppercased())
                                        .font(Ink.title(19))
                                        .frame(width: 34, height: 34).foregroundStyle(Ink.onPink)
                                        .background(Ink.pink, in: Circle()).accessibilityHidden(true)
                                    Text(table.party[index]).font(Ink.name(19))
                                        .lineLimit(2).help(table.party[index])
                                }
                            }
                        }.padding(.vertical, 2)
                    }.frame(minHeight: 64, maxHeight: 155)
                }
            }.padding(24).inkPanel()
            HStack(spacing: 18) {
                option(.custom, "Custom Encounter", "Choose creatures and set their numbers.", "square.stack.3d.up")
                option(.random, "Random Encounter", "Set a creature count and a total CR.", "dice")
            }
            .disabled(table.party.isEmpty)
            .opacity(table.party.isEmpty ? 0.7 : 1)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: 870, maxHeight: .infinity)
        .sheet(isPresented: $editing) { PartyEditor(table: table) }
        .sheet(isPresented: $bestiary) { BestiarySheet(library: library) }
    }

    func option(_ mode: Screen, _ name: String, _ subtitle: String, _ symbol: String) -> some View {
        let saved = table.pausedDraft(mode)
        let title = (saved == nil ? "Create " : "Resume ") + name
        let detail = saved.map { draft in
            let count = draft.picked.count
            let label = "\(count) " + (count == 1 ? "creature" : "creatures")
            return label + (mode == .random ? " · \(draft.pins.count) kept" : " in your lineup")
        } ?? subtitle
        return Button { table.begin(mode, library: library) } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: symbol).font(.system(size: 24))
                    Spacer()
                    Image(systemName: "arrow.right").font(.title3).frame(width: 43, height: 31).pinkLabel()
                }.foregroundStyle(Ink.text).padding(.bottom, 10)
                Text(title).font(Ink.title(23))
                Text(detail).foregroundStyle(Ink.muted).font(Ink.info(15)).fixedSize(horizontal: false, vertical: true).frame(minHeight: 36, alignment: .topLeading)
            }
            .padding(24).frame(maxWidth: .infinity, alignment: .leading).inkPanel(Ink.tile).contentShape(Rectangle())
        }
        .buttonStyle(InkChoice()).accessibilityLabel(title).accessibilityHint(detail)
    }
}
