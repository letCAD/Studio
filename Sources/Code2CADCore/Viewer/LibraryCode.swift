import Foundation

// Where the code of a part from letCAD's Parts library is, such as HexNut's: the model only has the line that places it
public struct LibraryCode: Codable, Sendable, Equatable {
    public let name: String  // "HexNut", or "JST.header" for what a type makes
    public let file: String  // "Nuts.swift"
    public let line: Int  // of its declaration, from 0
    public let text: String  // the whole file

    // owner: the struct that makes the part, when it has one; model: its Swift files; library: the library's. Nil for a part of the model's own code
    public static func find(_ part: String, owner: String?, model: [String], library: [(file: String, text: String)]) -> LibraryCode? {
        if let owner, !owner.isEmpty {
            // the model's own type of that name comes first, as for the compiler
            return model.contains { line(of: owner, in: $0) != nil } ? nil : code(owner, nil, library)
        }
        // made by a member of a type, `USBC.receptacle()` or `ph.header`, so no struct is known: the start of its statement has it
        for text in model {
            let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            guard var at = lines.firstIndex(where: { !$0.hasPrefix("//") && ($0.contains(".part(\"\(part)\"") || $0.contains(".ghost(\"\(part)\"")) }) else { continue }
            while at > 0, lines[at].hasPrefix(".") { at -= 1 }
            guard let made = lines[at].prefixMatch(of: /(\w+)\.(\w+)/) else { return nil }
            var type = String(made.1)
            if type.first?.isLowercase == true {  // a constant: what it was set to
                guard let set = (try? Regex<(Substring, Substring)>("\\b\(type)(?:: \\w+)? = ([A-Z]\\w*)\\("))?.wordBoundaryKind(.simple), let found = text.firstMatch(of: set) else { return nil }
                type = String(found.1)
            }
            return model.contains { line(of: type, in: $0) != nil } ? nil : code(type, String(made.2), library)
        }
        return nil
    }

    private static func code(_ type: String, _ member: String?, _ library: [(file: String, text: String)]) -> LibraryCode? {
        for (file, text) in library {
            guard let start = line(of: type, in: text) else { continue }
            let lines = text.components(separatedBy: "\n")
            if let member, let pattern = try? Regex("^    public (?:static )?(?:func|var|let) \(member)\\b") {
                let end = lines[start...].firstIndex { $0.hasPrefix("}") } ?? lines.endIndex
                if let at = lines[start..<end].firstIndex(where: { $0.contains(pattern) }) { return LibraryCode(name: "\(type).\(member)", file: file, line: at, text: text) }
            }
            return LibraryCode(name: type, file: file, line: start, text: text)
        }
        return nil
    }

    private static func line(of type: String, in text: String) -> Int? {
        guard let pattern = try? Regex("^(?:public )?(?:final )?(?:struct|enum|class) \(type)\\b") else { return nil }
        return text.components(separatedBy: "\n").firstIndex { $0.contains(pattern) }
    }
}
