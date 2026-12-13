import SwiftUI

@main
struct PartyUpApp: App {
    @State private var table: Table
    private let library: Result<Library, Error>
    private let preview = Bundle.main.object(forInfoDictionaryKey: "PartyUpInkPreview") as? Bool == true

    init() {
        let profile = preview ? Table.inkPreview() : Table()
        _table = State(initialValue: profile)
        let directory = profile.store.url.deletingLastPathComponent().appendingPathComponent("Bestiary", isDirectory: true)
        library = Result { try Library.load(directory: directory) }
    }

    var body: some Scene {
        Window(Text(preview ? "Party Up — Bestiary Preview · Sample Party" : "Party Up"), id: "party-up") {
            switch library {
            case .success(let catalog):
                PlayWindow(table: table, library: catalog)
            case .failure(let error):
                ContentUnavailableView("Can’t open the bestiary", systemImage: "book.closed",
                    description: Text("\(error.localizedDescription) Rebuild the app with its SRD folder."))
                    .frame(width: 560, height: 300).inkTheme()
            }
        }
        .defaultSize(width: 1120, height: 760)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .undoRedo) {
                if table.screen == .combat {
                    Button("Undo HP Change") { table.combat?.undoHP() }
                        .keyboardShortcut("z", modifiers: .command)
                        .disabled(table.combat?.canUndo != true)
                } else {
                    Button("Undo") { NSApp.sendAction(Selector(("undo:")), to: nil, from: nil) }
                        .keyboardShortcut("z", modifiers: .command)
                    Button("Redo") { NSApp.sendAction(Selector(("redo:")), to: nil, from: nil) }
                        .keyboardShortcut("z", modifiers: [.command, .shift])
                }
            }
        }
    }
}

struct PlayWindow: View {
    let table: Table
    let library: Library
    @State private var showCredit = false

    var body: some View {
        Group {
            switch table.screen {
            case .home: Home(table: table, library: library)
            case .custom, .random: EncounterView(table: table, library: library, draft: table.draft)
            case .initiative: InitiativeView(table: table)
            case .combat: CombatView(table: table)
            }
        }
        .padding(Ink.spacing)
        .frame(minWidth: 940, maxWidth: .infinity, minHeight: 605, maxHeight: .infinity)
        .background(Ink.canvas.ignoresSafeArea())
        .inkTheme()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showCredit = true } label: {
                    Label("SRD 5.2.1", systemImage: "book.closed").labelStyle(.titleAndIcon).font(Ink.info(13)).foregroundStyle(Ink.text)
                }
                .help("SRD attribution and changes")
            }
        }
        .sheet(isPresented: $showCredit) {
            VStack(alignment: .leading, spacing: 18) {
                Heading("Sources & licenses", 25)
                ScrollView {
                    Text(verbatim: library.notice).textSelection(.enabled).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                }.frame(height: 342)
                Ink.gap
                HStack {
                    Link("SRD 5.2.1", destination: URL(string: "https://www.dndbeyond.com/srd")!).tint(Ink.warning)
                    Link("CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/legalcode")!).tint(Ink.warning)
                    Spacer()
                    Button("Done") { showCredit = false }.prominent().keyboardShortcut(.defaultAction)
                }
            }
            .padding(28).frame(width: 565).background(Ink.canvas).inkTheme()
        }
    }
}
