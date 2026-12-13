import XCTest
@testable import PartyUp

final class CreditMarkdownTests: XCTestCase {
    // A canonical party-up/1 export from before Credits was an optional section.
    private let legacy = """
    ---
    format: party-up/1
    id: local/echo-moth
    name: "Echo Moth"
    kind: "Tiny Fey"
    cr: "1/2"
    hp: 7
    ac: 11
    initiative_bonus: 2
    speed: "Fly 25 ft."
    abilities: [3,14,10,5,11,12]
    tags: ["night","echo"]
    ---

    ## Actions

    ### Echo
    Repeat a sound from the last minute.

    """

    func testUncreditedFilesKeepTheirOriginalEncoding() throws {
        let monster = try MonsterMarkdown.parse(legacy)
        XCTAssertNil(monster.credits)
        XCTAssertEqual(try MonsterMarkdown.encode(monster), legacy)
    }

    func testMultipleGenerationsKeepTheFullBundledNotice() throws {
        let notice = try Library.load().notice.trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertTrue(notice.contains("\n\n"))
        var first = try MonsterMarkdown.parse(legacy)
        let source = Entry(name: "Source", text: notice)
        let originalChange = Entry(name: "Changes", text: "Changed movement.\n\n  Left the senses unchanged.  ")
        first.credits = [source, originalChange]
        let exported = try MonsterMarkdown.encode(first)
        XCTAssertTrue(exported.contains("## Credits\n\n### Source\n" + notice + "\n"))
        var second = try MonsterMarkdown.parse(exported.replacingOccurrences(of: "\n", with: "\r\n"))
        XCTAssertEqual(second, first)
        let laterChange = Entry(name: "Changes", text: "Added the echo.\nRetained the earlier notice.")
        second.credits?.append(laterChange)
        let restored = try MonsterMarkdown.parse(MonsterMarkdown.encode(second))
        XCTAssertEqual(restored.credits, [source, originalChange, laterChange])
        XCTAssertEqual(restored, second)
    }

    func testCreditSectionCanPrecedeOtherEntriesWithoutAbsorbingThem() throws {
        let source = legacy.replacingOccurrences(of: "## Actions", with: """
        ## Credits

        ### Author
        Lark & Finch
        https://example.org/notes

        ## Actions
        """)
        let monster = try MonsterMarkdown.parse(source)
        XCTAssertEqual(monster.credits, [Entry(name: "Author", text: "Lark & Finch\nhttps://example.org/notes")])
        XCTAssertEqual(monster.actions, [Entry(name: "Echo", text: "Repeat a sound from the last minute.")])
        XCTAssertEqual(try MonsterMarkdown.parse(MonsterMarkdown.encode(monster)), monster)
    }

    func testIncompleteOrAmbiguousCreditsFailInsteadOfDisappearing() throws {
        for body in [
            "## Credits", "## Credits\nUnattached text", "## Credits\n### \nNo title",
            "## Credits\n### Source\n  \n", "## Credits\n### Source\n## Details",
            "## Credits\n### Source\nFirst\n## Credits\n### Source\nSecond",
            "## Credits\n### Source\nText\n---\nname: Another",
            "## Credits\n### " + String(repeating: "a", count: 121) + "\nText"
        ] {
            XCTAssertThrowsError(try MonsterMarkdown.parse(legacy + "\n" + body), body) {
                XCTAssertTrue($0.localizedDescription.contains("Credits") || $0.localizedDescription.contains("Line"))
            }
        }
        var monster = try MonsterMarkdown.parse(legacy)
        let valid = Entry(name: "Source", text: "Example")
        let invalid: [[Entry]] = [
            [], [Entry(name: "Source", text: "Notice\n### Unintended entry\nMore")],
            [Entry(name: "Source", text: "Notice\n")], Array(repeating: valid, count: 129)
        ]
        for credits in invalid {
            monster.credits = credits
            XCTAssertThrowsError(try MonsterMarkdown.validate(monster))
            XCTAssertThrowsError(try MonsterMarkdown.encode(monster))
        }
    }
}
