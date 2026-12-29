import Foundation
import Testing

// Swift takes the first case that matches and says nothing, so a path used twice sends one ask to the other's code. The
// viewer's server has a dictionary, which stops the program when a path is there twice
@Test(arguments: [("StudioServer/Server/Requests.swift", #""([A-Z]+ /[^"]*)": \."#), ("Command/StartPage.swift", #"case \(("[A-Z]+", "[^"]+")\)"#)])
func eachPathIsAnsweredOnce(_ file: String, _ route: String) throws {
    let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(
        "Sources")
    let text = try String(contentsOf: sources.appendingPathComponent(file), encoding: .utf8)
    let routes = text.matches(of: try Regex<(Substring, Substring)>(route)).map { String($0.output.1) }
    #expect(routes.count > 5)
    #expect(Dictionary(grouping: routes) { $0 }.filter { $1.count > 1 }.keys.sorted() == [])
}
