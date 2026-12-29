import Foundation
import Testing

// Swift takes the first case that matches and says nothing: a path used twice in a server's switch sends one ask to the other's code
@Test(arguments: ["Code2CAD/Server/Server.swift", "Command/StartPage.swift"]) func eachPathIsAnsweredOnce(_ file: String) throws {
    let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
    let routes = try String(contentsOf: sources.appendingPathComponent(file), encoding: .utf8).matches(of: /case \(("[A-Z]+", "[^"]+")\)/).map { String($0.1) }
    #expect(!routes.isEmpty)
    #expect(Dictionary(grouping: routes) { $0 }.filter { $1.count > 1 }.keys.sorted() == [])
}
