import Foundation

private extension Monster {
    var markdownCredits: [Entry] { credits ?? [] }
}

/// The deliberately small party-up/1 dialect. No YAML, Markdown or HTML evaluation.
enum MonsterMarkdown {
    static let maxBytes = 256 * 1024
    private static let fields: Set<String> = [
        "format", "id", "name", "kind", "cr", "hp", "ac", "initiative_bonus", "speed", "abilities", "tags"
    ]
    private static let sections: [(String, KeyPath<Monster, [Entry]>)] = [
        ("Details", \.details), ("Traits", \.traits), ("Actions", \.actions), ("Spells", \.spells),
        ("Credits", \.markdownCredits)
    ]

    private struct Problem: LocalizedError {
        let field: String
        let message: String
        let line: Int?
        init(_ field: String, _ message: String, _ line: Int? = nil) {
            self.field = field
            self.message = message
            self.line = line
        }
        var errorDescription: String? {
            (line.map { "Line \($0) · " } ?? "") + "\(field) — \(message)"
        }
    }

    static func parse(_ text: String) throws -> Monster {
        try checkSize(text)
        let source = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        guard lines.first == "---" else { throw Problem("Header", "Start the file with --- on its own line.", 1) }
        guard let end = lines.dropFirst().firstIndex(of: "---") else {
            throw Problem("Header", "Close the header with --- on its own line.")
        }

        var values: [String: String] = [:]
        var locations: [String: Int] = [:]
        for i in 1..<end {
            let line = lines[i]
            if trim(line).isEmpty { continue }
            guard let colon = line.firstIndex(of: ":") else {
                throw Problem("Header", "Use one field per line, such as hp: 12.", i + 1)
            }
            let key = trim(String(line[..<colon]))
            guard fields.contains(key) else { throw Problem(String(key.prefix(40)), "Unknown header field.", i + 1) }
            guard values[key] == nil else { throw Problem(key, "Keep just one copy of this field.", i + 1) }
            let raw = trim(String(line[line.index(after: colon)...]))
            guard !raw.isEmpty else { throw Problem(key, "Supply a value.", i + 1) }
            if raw.hasPrefix("\"") {
                guard let decoded = try? JSONDecoder().decode(String.self, from: Data(raw.utf8)) else {
                    throw Problem(key, "Check the double quotes and backslash escapes.", i + 1)
                }
                values[key] = decoded
            } else {
                values[key] = raw
            }
            locations[key] = i + 1
        }

        func required(_ key: String) throws -> String {
            guard let value = values[key] else { throw Problem(key, "Add this required field to the header.") }
            return value
        }
        func integer(_ key: String) throws -> Int {
            guard let n = Int(try required(key)) else { throw Problem(key, "Use a whole number.", locations[key]) }
            return n
        }
        guard try required("format") == "party-up/1" else {
            throw Problem("format", "This version reads party-up/1.", locations["format"])
        }
        let cr = try required("cr")
        let cr8: Int
        if cr == "none" { cr8 = CR.unrated }
        // Keep the file format strict about decimal precision and notation.
        // The shared parser checks mixed numbers, fractions and the CR limit.
        else if cr.range(of: #"\A([0-9]+\.[0-9]{1,3}0*|[0-9 \t/⁄⅛¼⅜½⅝¾⅞]+)\z"#, options: .regularExpression) != nil,
              let number = CR.parse(cr) { cr8 = number }
        else {
            throw Problem("cr", "Use none or 0 to 200 in eighths, such as 1/2 or 1.25.", locations["cr"])
        }
        var scores = Array(repeating: 10, count: 6)
        if let raw = values["abilities"] {
            guard let list = try? JSONDecoder().decode([Int].self, from: Data(raw.utf8)) else {
                throw Problem("abilities", "Use six integers in brackets, such as [12, 10, 11, 5, 14, 8].", locations["abilities"])
            }
            scores = list
        }
        var tags: [String]?
        if let raw = values["tags"] {
            if let list = try? JSONDecoder().decode([String].self, from: Data(raw.utf8)) {
                tags = list.isEmpty ? nil : list
            } else {
                guard raw.hasPrefix("["), raw.hasSuffix("]"),
                      !raw.dropFirst().dropLast().contains(where: { "[]\"".contains($0) }) else {
                    throw Problem("tags", "Use [forest, fey] or a list of double-quoted strings.", locations["tags"])
                }
                tags = String(raw.dropFirst().dropLast()).components(separatedBy: ",").map(trim)
            }
        }
        let body = try readBody(lines[(end + 1)...])
        let shared = values["initiative_bonus"] == "shared"
        let hp = try integer("hp")
        let notes = Monster.variantDetails(body["Details"] ?? [], hp: hp, cr8: cr8, credit: body["Credits"]?.first?.name)
        let result = try Monster(
            id: required("id"), name: required("name"), kind: values["kind"] ?? "Creature",
            cr8: cr8, ac: integer("ac"), hp: hp,
            initiative: shared || values["initiative_bonus"] == nil ? 0 : integer("initiative_bonus"),
            speed: values["speed"] ?? "30 ft.", abilities: scores,
            details: notes, traits: body["Traits"] ?? [],
            actions: body["Actions"] ?? [], spells: body["Spells"] ?? [], page: 0, tags: tags,
            credits: body["Credits"], sharedInitiative: shared ? true : nil
        )
        do { try validate(result) }
        catch let issue as Problem {
            throw Problem(issue.field, issue.message, issue.line ?? locations[issue.field])
        }
        return result
    }

    private static func readBody(_ lines: ArraySlice<String>) throws -> [String: [Entry]] {
        var body: [String: [Entry]] = [:]
        var section = ""
        var heading: (name: String, line: Int)?
        var description: [String] = []
        func finish() throws {
            guard let heading else { return }
            let text = description.joined(separator: "\n").trimmingCharacters(in: CharacterSet(charactersIn: "\n"))
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw Problem(section, "Add a description under \(heading.name).", heading.line)
            }
            body[section, default: []].append(Entry(name: heading.name, text: text))
            description.removeAll()
        }
        for i in lines.indices {
            let line = lines[i]
            if line.hasPrefix("### ") {
                try finish()
                guard !section.isEmpty else { throw Problem("Entry", "Add a section such as ## Actions first.", i + 1) }
                let name = trim(String(line.dropFirst(4)))
                try checkLabel(name, field: section, line: i + 1)
                heading = (name, i + 1)
            } else if line.hasPrefix("## ") {
                try finish()
                heading = nil
                section = trim(String(line.dropFirst(3)))
                guard sections.contains(where: { $0.0 == section }) else {
                    throw Problem("Section", "Use ## Details, ## Traits, ## Actions, ## Spells or ## Credits.", i + 1)
                }
                guard body[section] == nil else { throw Problem(section, "Merge duplicate sections.", i + 1) }
                body[section] = []
            } else if reserved(line) {
                throw Problem("Body", "Expected a ## section or ### entry. Indent literal headings or --- by one space.", i + 1)
            } else if heading != nil {
                description.append(line)
            } else if !trim(line).isEmpty {
                throw Problem("Body", "Add a ### entry heading before this description.", i + 1)
            }
        }
        try finish()
        return body
    }

    static func validate(_ monster: Monster) throws {
        guard monster.page == 0 else { throw Problem("Source", "Only user-created monsters can use this format.") }
        guard monster.id.utf8.count <= 128,
              monster.id.range(of: #"\A[a-z0-9]+([/-][a-z0-9]+)*\z"#, options: .regularExpression) != nil else {
            throw Problem("id", "Use up to 128 lowercase letters or digits separated by hyphens or slashes, like local/bell-hound.")
        }
        try checkLabel(monster.name, field: "name")
        try checkLabel(monster.kind, field: "kind")
        try checkLabel(monster.speed, field: "speed")
        guard (CR.unrated...1600).contains(monster.cr8) else { throw Problem("cr", "Use none or 0 to 200 in eighths.") }
        guard (1...99999).contains(monster.hp) else { throw Problem("hp", "Use 1 to 99999.") }
        guard (0...99).contains(monster.ac) else { throw Problem("ac", "Use 0 to 99.") }
        guard (-99...99).contains(monster.initiative) else { throw Problem("initiative_bonus", "Use −99 to 99.") }
        guard monster.abilities.count == 6, monster.abilities.allSatisfy({ (1...30).contains($0) }) else {
            throw Problem("abilities", "Supply six scores from 1 to 30 in STR, DEX, CON, INT, WIS, CHA order.")
        }
        if let tags = monster.tags {
            guard (1...32).contains(tags.count) else { throw Problem("tags", "Use up to 32 tags or omit the list.") }
            for tag in tags { try checkLabel(tag, field: "tags", limit: 40) }
        }
        if monster.credits?.isEmpty == true {
            throw Problem("Credits", "Add a ### entry with its source or change notice, or omit the section.")
        }
        for (section, path) in sections {
            let entries = monster[keyPath: path]
            guard entries.count <= 128 else { throw Problem(section, "Use at most 128 entries.") }
            for entry in entries {
                try checkLabel(entry.name, field: section)
                let field = "\(section) · \(entry.name)"
                guard !entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      !entry.text.hasPrefix("\n"), !entry.text.hasSuffix("\n"),
                      !entry.text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control && $0 != "\n" && $0 != "\t" }) else {
                    throw Problem(field, "Supply a description without control characters or outer line breaks.")
                }
                guard !entry.text.components(separatedBy: "\n").contains(where: reserved) else {
                    throw Problem(field, "Indent lines starting with # or containing only --- by one space.")
                }
            }
        }
        try checkSize(render(monster))
    }

    static func encode(_ monster: Monster) throws -> String {
        try validate(monster)
        return try render(monster)
    }

    private static func render(_ monster: Monster) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        func quoted<T: Encodable>(_ value: T) throws -> String {
            String(decoding: try encoder.encode(value), as: UTF8.self)
        }
        let cr = [1: "1/8", 2: "1/4", 4: "1/2"][monster.cr8] ?? CR.input(monster.cr8)
        let initiative = monster.sharesInitiative ? "shared" : String(monster.initiative)
        var lines = try [
            "---", "format: party-up/1", "id: \(monster.id)", "name: \(quoted(monster.name))",
            "kind: \(quoted(monster.kind))", "cr: \"\(cr)\"", "hp: \(monster.hp)", "ac: \(monster.ac)",
            "initiative_bonus: \(initiative)", "speed: \(quoted(monster.speed))",
            "abilities: \(quoted(monster.abilities))"
        ]
        if let tags = monster.tags { lines.append("tags: \(try quoted(tags))") }
        lines.append("---")
        for (name, path) in sections where !monster[keyPath: path].isEmpty {
            lines += ["", "## \(name)"]
            for entry in monster[keyPath: path] { lines += ["", "### \(entry.name)", entry.text] }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func trim(_ value: String) -> String { value.trimmingCharacters(in: .whitespaces) }
    private static func reserved(_ line: String) -> Bool {
        line.hasPrefix("#") || (line.hasPrefix("-") && trim(line) == "---")
    }
    private static func checkSize(_ text: String) throws {
        guard text.utf8.count <= maxBytes else { throw Problem("File", "Keep one monster under 256 KiB including its header.") }
    }

    private static func checkLabel(_ value: String, field: String, limit: Int = 120, line: Int? = nil) throws {
        guard (1...limit).contains(value.count), value == trim(value),
              value.rangeOfCharacter(from: .newlines) == nil,
              !value.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else {
            throw Problem(field, "Use 1 to \(limit) characters on one line without outer spaces.", line)
        }
    }
}
