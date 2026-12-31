import Foundation
import Testing
@testable import StudioCore

@Suite struct AskPageTests {
    private func page(_ answer: Asking.Answer? = nil, _ preview: AskPage.Preview? = nil) -> AskPage {
        var page = AskPage(AskSettings(), hasKey: true)
        (page.answer, page.preview) = (answer, preview)
        return page
    }
    private func answer(_ text: String = "", files: Int = 1, problems: [String] = [], tries: Int = 1) -> Asking.Answer {
        .init(text: text, files: (0..<files).map { .init(name: "\($0).swift", text: "", kind: "new", added: [], removed: 0) }, edits: [], problems: problems, tries: tries, tokensIn: 12345, tokensOut: 67)
    }

    @Test func saysWhereItIs() {
        #expect(page().says(nil) == "")
        #expect(page(answer("How wide?", files: 0)).says(nil) == "How wide?")
        #expect(page(answer("A lid."), .init(.building)).says(nil) == "A lid.\n\nIt compiles. Building the part…")
        #expect(page(answer(), .init(.failed, problems: ["no solid"])).says(nil) == "The part can’t be shown: no solid")
        let found = page(answer(), .init(.shown, problems: ["too thin"]))
        #expect(found.says(nil) == "It builds, but:" && found.wrong(nil) == ["too thin"])
        #expect(found.says(.init(isBuilding: true, issues: ["old"])) == "In the model, building it…" && found.wrong(.init(isBuilding: true, issues: ["old"])).isEmpty)
        #expect(found.says(.init(isBuilding: false, issues: [])).hasPrefix("In the model, built and checked") && found.wrong(.init(isBuilding: false, issues: ["thin"])) == ["thin"])
        let failed = page(answer(problems: ["error"], tries: 3))
        #expect(failed.says(nil).contains("after 3 tries") && failed.wrong(nil) == ["error"] && failed.count == "12,345 tokens sent, 67 received, in 3 tries")
    }

    @Test func saysWhoIsAsked() throws {
        #expect(page().chosen.hasPrefix("xAI, ") && page().goes.contains("charges it to your key"))
        #expect(AskPage(AskSettings(), hasKey: false).chosen == "Choose a provider and add your key")
        var here = AskSettings()
        here.provider = AskProvider.own
        let page = AskPage(here, hasKey: false)
        #expect(page.isReady && page.thinking == nil && page.chosen == "Another address, no model chosen" && !page.goes.contains("charges"))
        #expect(try JSONDecoder().decode(AskPage.self, from: JSONEncoder().encode(page)).providers.count == AskProvider.all.count)
    }

    @Test func readsWhatIsWritten() {
        #expect(AskPage.writing("A cup").words == "A cup" && AskPage.writing("A cup\n```swift Cu").file == nil)
        let one = AskPage.writing("A cup\n\n```swift Sources/Cup/Cup.swift\nlet a = 1\nlet")
        #expect(one.words == "A cup" && one.file?.name == "Cup.swift" && one.file?.text == "let a = 1\nlet")
        let two = AskPage.writing("A cup\n```swift Cup.swift\na\n```\nand\n```swift Lid.swift\nb\n```\nDone")
        #expect(two.words == "A cup\nand\nDone" && two.file?.name == "Lid.swift" && two.file?.text == "b")
    }

    @Test func marksNewLines() {
        let file = Asking.File(name: "Cup.swift", text: "", kind: "changed", added: [7, 1, 2, 3], removed: 1)
        #expect(file.hunks == [GitHunk(at: 0, count: 3), GitHunk(at: 6, count: 1)])
    }
}
