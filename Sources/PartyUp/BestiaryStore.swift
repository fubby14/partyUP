import Foundation

struct BestiaryError: LocalizedError {
    let reason: String
    init(_ reason: String) { self.reason = reason }
    var errorDescription: String? { reason }
}

// Personal files are independent. A single malformed entry must never prevent
// the GM from opening the party, the bundled cards, or other valid entries.
struct BestiaryStore {
    let directory: URL
    static let maxBytes = MonsterMarkdown.maxBytes

    struct Contents {
        var entries: [Monster] = []
        var warnings: [String] = []
    }

    static func readMonster(at file: URL) throws -> Monster {
        let metadata = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard metadata.isRegularFile == true, metadata.isSymbolicLink != true,
              ["md", "markdown"].contains(file.pathExtension.lowercased()) else {
            throw BestiaryError("Choose an individual .md or .markdown file.")
        }
        guard (metadata.fileSize ?? 0) <= maxBytes else {
            throw BestiaryError("The Markdown file must be 256 KB or smaller.")
        }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maxBytes + 1) ?? Data()
        guard data.count <= maxBytes, let source = String(data: data, encoding: .utf8) else {
            throw BestiaryError("Use plain UTF-8 Markdown, at most 256 KB.")
        }
        return try MonsterMarkdown.parse(source)
    }

    static func checkCollision(_ monster: Monster, against pool: [Monster]) throws {
        if let match = pool.first(where: { $0.id == monster.id }) {
            throw BestiaryError("“\(match.name)” already uses this ID. Set a new ID under Advanced and use a unique name.")
        }
        if pool.contains(where: { $0.name.localizedCaseInsensitiveCompare(monster.name) == .orderedSame }) {
            throw BestiaryError("A creature named “\(monster.name)” already exists. Give this one a different name.")
        }
    }

    func read(alongside bundled: [Monster]) throws -> Contents {
        var result = Contents()
        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil,
                                                              options: [.skipsHiddenFiles])
        } catch CocoaError.fileReadNoSuchFile { return result }
        for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
            where ["md", "markdown"].contains(url.pathExtension.lowercased()) {
            do {
                let monster = try Self.readMonster(at: url)
                try Self.checkCollision(monster, against: bundled + result.entries)
                result.entries.append(monster)
            } catch {
                result.warnings.append("\(url.lastPathComponent) — \(error.localizedDescription)")
            }
        }
        return result
    }

    static func document(for monster: Monster) throws -> Data {
        guard monster.isPersonal else { throw BestiaryError("Only personal monsters can be saved here.") }
        let text = try MonsterMarkdown.encode(monster)
        guard text.utf8.count <= maxBytes else { throw BestiaryError("Keep the card under 256 KB.") }
        guard try MonsterMarkdown.parse(text) == monster else {
            throw BestiaryError("The Markdown couldn’t preserve all fields. Check headings, tags and descriptions.")
        }
        return Data(text.utf8)
    }

    func insert(_ monster: Monster) throws {
        let data = try Self.document(for: monster)
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        // IDs contain only validated lowercase kebab segments. Their namespace
        // separators are never interpreted as directories.
        let stem = monster.id.replacingOccurrences(of: "/", with: "__")
        let destination = directory.appendingPathComponent(stem + ".md")
        let temporary = directory.appendingPathComponent(".\(UUID().uuidString).tmp")
        try data.write(to: temporary, options: .withoutOverwriting)
        defer { try? fm.removeItem(at: temporary) }
        do {
            try fm.moveItem(at: temporary, to: destination)
        } catch CocoaError.fileWriteFileExists {
            throw BestiaryError("A file with this ID already exists. Use a new ID to keep both files.")
        }
    }
}
