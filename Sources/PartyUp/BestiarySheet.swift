import SwiftUI
import UniformTypeIdentifiers

private extension UTType {
    static var monsterMarkdown: UTType { UTType(filenameExtension: "md") ?? .plainText }
    static var monsterImportTypes: [UTType] {
        let alternate = UTType(filenameExtension: "markdown") ?? .plainText
        return alternate == .monsterMarkdown ? [.monsterMarkdown] : [.monsterMarkdown, alternate]
    }
}

private struct MarkdownFile: FileDocument {
    static var readableContentTypes: [UTType] { [.monsterMarkdown] }
    let data: Data

    init(monster: Monster) throws { data = try BestiaryStore.document(for: monster) }
    init(configuration: ReadConfiguration) throws {
        guard let contents = configuration.file.regularFileContents else {
            throw BestiaryError("Choose one Markdown file.")
        }
        data = contents
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct ExportMonsterButton: View {
    let monster: Monster
    var title = "Export Markdown…"
    @State private var exporting = false
    @State private var file: MarkdownFile?
    @State private var problem: String?

    var body: some View {
        Button {
            do {
                file = try MarkdownFile(monster: monster)
                exporting = true
            } catch { problem = error.localizedDescription }
        } label: {
            Label(title, systemImage: "square.and.arrow.up")
        }
        .fileExporter(isPresented: $exporting, document: file, contentType: .monsterMarkdown,
                      defaultFilename: String(monster.id.split(separator: "/").last ?? "monster") + ".md") { result in
            if case .failure(let error) = result { problem = error.localizedDescription }
        }
        .alert("Couldn’t export the monster", isPresented: Binding(get: { problem != nil },
                                                                   set: { if !$0 { problem = nil } })) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
    }
}

struct BestiarySheet: View {
    let library: Library
    let example: Monster?
    @Environment(\.dismiss) private var dismiss
    @State private var importing = false
    private enum Step {
        case menu, picker, editor(MonsterBuilder.Origin)
    }
    @State private var step = Step.menu
    @State private var search = ""
    @State private var selection: String?
    @State private var draft = MonsterDraft()
    @State private var saved: Monster?
    @State private var problem: String?

    init(library: Library, exampleURL: URL? = Bundle.main.url(forResource: "bell-hound", withExtension: "md", subdirectory: "Examples")) {
        self.library = library
        self.example = exampleURL.flatMap { try? BestiaryStore.readMonster(at: $0) }
    }

    var body: some View {
        Group {
            switch step {
            case .menu:
                menu
            case .picker:
                MonsterSourcePicker(library: library, search: $search, selection: $selection, back: { step = .menu }) { source in
                    selection = source.id
                    draft = library.variantDraft(from: source)
                    step = .editor(.copy(source.name))
                }
            case .editor(let origin):
                MonsterBuilder(library: library, draft: $draft, origin: origin, cancel: {
                    step = origin.isCopy ? .picker : .menu
                }) {
                    saved = $0
                    step = .menu
                }
            }
        }
        .background(Ink.canvas).inkTheme()
        .fileImporter(isPresented: $importing, allowedContentTypes: UTType.monsterImportTypes) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let monster = try BestiaryStore.readMonster(at: url)
                draft = MonsterDraft(monster: monster)
                saved = nil
                step = .editor(.file(url.lastPathComponent))
            } catch {
                problem = error.localizedDescription
            }
        }
        .alert("Couldn’t read that monster", isPresented: Binding(get: { problem != nil },
                                                                 set: { if !$0 { problem = nil } })) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
    }

    private var menu: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Heading("Add Monster to Bestiary", 27)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 14) {
                choice("Import Markdown File", symbol: "doc.badge.plus", detail: "Review a party-up/1 file before saving.") {
                    importing = true
                }
                choice("Build a Monster", symbol: "pencil", detail: "Start with a name and fill in the card.") {
                    draft = MonsterDraft()
                    saved = nil
                    step = .editor(.blank)
                }
                choice("Copy a Monster", symbol: "doc.on.doc", detail: "Start from an existing monster in the SRD or your own bestiary.") {
                    saved = nil
                    search = ""
                    selection = nil
                    step = .picker
                }
            }
            if let example {
                ExportMonsterButton(monster: example, title: "Save Example Markdown…")
            }
            if let saved {
                Label("\(saved.name) added. Ready for custom and random encounters.", systemImage: "checkmark.circle.fill")
                    .font(Ink.label()).foregroundStyle(Ink.pink).lineLimit(2)
            }
            Heading("My monsters", 21)
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(library.warnings, id: \.self) { warning in
                        Text(warning).font(Ink.info(13)).foregroundStyle(Ink.warning).textSelection(.enabled)
                    }
                    if library.myMonsters.isEmpty {
                        Text("Saved creatures will appear here. Each one has its own Markdown file on this Mac.")
                            .foregroundStyle(Ink.muted)
                    }
                    ForEach(library.myMonsters.sorted { $0.name < $1.name }) { monster in
                        HStack(spacing: 12) {
                            Text("CR \(CR.label(monster.cr8))").font(Ink.label(13))
                                .padding(.vertical, 4).padding(.horizontal, 8).pinkLabel()
                            Text(monster.name).font(Ink.name()).lineLimit(2).help(monster.id)
                            Spacer()
                            ExportMonsterButton(monster: monster)
                        }
                        .padding(12).inkPanel()
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(24).frame(width: 900, height: 550)
    }

    private func choice(_ title: String, symbol: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 9) {
                Image(systemName: symbol).font(.system(size: 21)).foregroundStyle(Ink.pink).frame(height: 27)
                Heading(title, 21).lineLimit(1).minimumScaleFactor(0.9)
                Text(detail).font(Ink.info(14)).foregroundStyle(Ink.muted)
                    .fixedSize(horizontal: false, vertical: true).frame(minHeight: 34, alignment: .topLeading)
            }
            .padding(17).frame(maxWidth: .infinity, alignment: .leading).inkPanel(Ink.tile).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title)
    }
}

struct MonsterBuilder: View {
    let library: Library
    @Binding var draft: MonsterDraft
    enum Origin {
        case blank, file(String), copy(String)
        var isCopy: Bool { if case .copy = self { return true }; return false }
    }
    let origin: Origin
    let cancel: () -> Void
    let onSave: (Monster) -> Void
    @State private var saveError: String?
    @State private var initialDraft: MonsterDraft?
    @State private var confirmDiscard = false

    var body: some View {
        let review = Result { try draft.makeMonster() }
        let conflict = (try? review.get()).flatMap { monster -> String? in
            do { try BestiaryStore.checkCollision(monster, against: library.monsters); return nil }
            catch { return error.localizedDescription }
        }
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                switch origin {
                case .blank:
                    Heading("Build a Monster", 26)
                case .file(let filename):
                    Heading("Review Monster", 26).fixedSize()
                    Text(filename).font(Ink.info(13)).foregroundStyle(Ink.muted).lineLimit(1).truncationMode(.middle)
                case .copy(let source):
                    Heading("Edit a Copy", 26).fixedSize()
                    Text("From " + source).font(Ink.info(14)).foregroundStyle(Ink.muted).lineLimit(1).help(source)
                }
                Spacer()
                Button("Cancel") {
                    if origin.isCopy, let initialDraft, initialDraft != draft { confirmDiscard = true }
                    else { cancel() }
                }
                .keyboardShortcut(.cancelAction)
                .confirmationDialog("Discard changes to this copy?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                    Button("Discard Copy", role: .destructive, action: cancel)
                    Button("Keep Editing", role: .cancel) {}
                }
                Button(origin.isCopy ? "Save as New Monster" : "Save to Bestiary") {
                    do {
                        let monster = try review.get()
                        try library.add(monster)
                        onSave(monster)
                    } catch { saveError = error.localizedDescription }
                }
                .prominent().keyboardShortcut("s", modifiers: .command)
                .disabled((try? review.get()) == nil || conflict != nil)
            }
            HStack(alignment: .top, spacing: 14) {
                MonsterForm(draft: $draft).padding(12).frame(width: 403).inkPanel()
                switch review {
                case .success(let monster):
                    MonsterCard(monster: monster, name: monster.name, hp: monster.hp)
                case .failure(let issue):
                    InkPlaceholder(title: "Card preview", systemImage: "rectangle.stack",
                                   detail: issue.localizedDescription).inkPanel()
                }
            }
            if let issue = conflict ?? saveError {
                Text(issue).foregroundStyle(Ink.warning).font(Ink.info(14)).fixedSize(horizontal: false, vertical: true)
            } else {
                Group {
                    switch origin {
                    case .blank:
                        Text("Saved as a local Markdown file. Export a copy anytime from My monsters.")
                    case .file:
                        Text("Review and save a local copy. The original file stays untouched.")
                    case .copy:
                        HStack {
                            Text("Rename this copy freely. The original stays unchanged.").fixedSize()
                            Spacer()
                            if let monster = try? review.get() {
                                Text("New ID · " + monster.id).lineLimit(1).truncationMode(.middle).help(monster.id)
                            }
                        }
                    }
                }.foregroundStyle(Ink.muted).font(Ink.info(14))
            }
        }
        .onAppear { initialDraft = draft }
        .onChange(of: draft) { _, _ in saveError = nil }
        .padding(18).frame(width: 900, height: 550)
        .background(Ink.canvas).inkTheme()
    }
}
