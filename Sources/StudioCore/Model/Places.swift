import Foundation

// Where each size's number is in the Swift files, what the last commit had there, and the edits that write slider
// values into the code, so git shows them. Both viewers write sizes through these.

// a change git shows: from line `at` (from 0), the file has `count` lines where the last commit had `old`
public struct GitHunk: Codable, Sendable, Equatable {
    public let at, count: Int
    public var old: [String]
    public init(at: Int, count: Int, old: [String] = []) { (self.at, self.count, self.old) = (at, count, old) }
}

// a size is a `var field: Double = value` line, `: Int` or no type, after `struct Owner`; a switch's value is `true` or `false`,
// and an enum's is the name of a case, whose place in the enum is the size
public struct SizePlace: Codable, Sendable, Equatable {
    public let file: String
    public let line, column: Int  // of the number, from 0, in UTF-16
    public let text: String  // "var height: Double =", to find the line
    public let old: String  // the number as the file has it, or `true`
    public fileprivate(set) var committed: Double  // as the last commit had it, or the file when the line is new
    public var cases: [String]? = nil  // the enum's names, for a choice by name
    var isWhole: Bool { text.contains(": Int =") }

    // what the code has there as a number, and the other way round
    public func value(_ text: String) -> Double { cases.map { $0.firstIndex(of: text).map(Double.init) ?? .nan } ?? sizeNumber(text) }
    func written(_ value: Double) -> String? {
        guard let cases else { return boolText.contains(old) ? (value != 0 ? "true" : "false") : numberText(value) }
        return Int(exactly: value).flatMap { cases.indices.contains($0) ? cases[$0] : nil }
    }
}

// a number replaced in a file, only if it is still `old` there
public struct NumberEdit: Codable, Sendable, Equatable {
    public let file: String
    public let line, column: Int  // from 0
    public let old, new: String
    public init(file: String, line: Int, column: Int, old: String, new: String) {
        (self.file, self.line, self.column, self.old, self.new) = (file, line, column, old, new)
    }

    // a number for a number, either may be negative, or `true` for `false`, so nothing else can be written into the code this way
    public var swapsValues: Bool {
        if boolText.contains(old) { return boolText.contains(new) }
        return old.wholeMatch(of: /-?\d+(\.\d+)?/) != nil && new.wholeMatch(of: /-?\d{1,6}(\.\d{1,6})?/) != nil
    }

    // the file with it, nil when the old one isn't there
    public func made(in text: String) -> String? {
        var lines = text.components(separatedBy: "\n")
        guard lines.indices.contains(line) else { return nil }
        var units = Array(lines[line].utf16)
        let end = column + old.utf16.count
        guard column >= 0, end <= units.count, units[column..<end].elementsEqual(old.utf16) else { return nil }
        units.replaceSubrange(column..<end, with: new.utf16)
        lines[line] = String(decoding: units, as: UTF16.self)
        return lines.joined(separator: "\n")
    }

    // the name of a case for another one of the same enum, where a size holds it. texts: the model's files
    public func swapsCases(in texts: [String: String]) -> Bool {
        EnumSize.find(in: texts)[file]?.contains { $0.line == line && $0.column == column && $0.name == old && $0.names.contains(new) } == true
    }
}

public enum SizePlaces {
    // texts: the model's files by name; sizes: each size's struct and property; hunks: git's changes by file
    public static func find(texts: [String: String], sizes: [(key: String, owner: String, field: String)],
                            hunks: [String: [GitHunk]] = [:]) -> [String: SizePlace] {
        var out: [String: SizePlace] = [:]
        let files = texts.keys.sorted().map { ($0, texts[$0]!.components(separatedBy: "\n")) }
        let enums = EnumSize.find(in: texts)
        for size in sizes {
            if let (file, found) = enums.sorted(by: { $0.key < $1.key }).lazy.compactMap({ file, all in
                all.first { $0.owner.last == size.owner && $0.field == size.field }.map { (file, $0) }
            }).first {
                let line = texts[file]!.components(separatedBy: "\n")[found.line]
                var place = SizePlace(file: file, line: found.line, column: found.column, text: line.slice(utf16: 0, found.column).trimmingCharacters(in: .whitespaces),
                                      old: found.name, committed: Double(found.value), cases: found.names)
                if let was = before("^\\s*(?:\\w+ )?var \(size.field)\\s*(?::\\s*[\\w.]+\\s*)?=\\s*[\\w.]*\\.(\\w+)", line: found.line, hunks: hunks[file] ?? []),
                   case let value = place.value(was), value.isFinite { place.committed = value }
                out[size.key] = place
                continue
            }
            guard let place = place(files, size.owner, size.field) else { continue }
            let (file, line, start, old) = place
            out[size.key] = SizePlace(file: file, line: line, column: start.utf16.count, text: start.trimmingCharacters(in: .whitespaces), old: old,
                                      committed: committed(field: size.field, file: file, line: line, old: old, hunks: hunks[file] ?? []))
            // it may have been a Double with decimals then, which an Int can't go back to
            if let place = out[size.key], place.isWhole { out[size.key]?.committed = place.committed.rounded() }
        }
        return out
    }

    // the first file with `struct Owner` decides: the property after it, or none
    private static func place(_ files: [(String, [String])], _ owner: String, _ field: String) -> (String, Int, String, String)? {
        guard let ownerPattern = (try? Regex("\\bstruct \(owner)\\b"))?.wordBoundaryKind(.simple),
              let numberPattern = try? Regex<(Substring, Substring, Substring)>("^(\\s*(?:public )?var \(field)(?:: (?:Double|Int|Bool))? = )((?:true|false)\\b|-?[\\d.]*)") else { return nil }
        for (file, lines) in files {
            guard let from = lines.firstIndex(where: { $0.contains(ownerPattern) }) else { continue }
            guard let line = lines.indices.first(where: { $0 > from && lines[$0].contains(numberPattern) }),
                  let m = lines[line].firstMatch(of: numberPattern) else { return nil }
            return (file, line, String(m.1), String(m.2))
        }
        return nil
    }

    // the code is what counts: a size is changed when its value isn't the one in the last commit
    static func committed(field: String, file: String, line: Int, old: String, hunks: [GitHunk]) -> Double {
        // a line the last commit didn't have: what the file says now
        sizeNumber(before("^\\s*(?:public )?var \(field)(?:: (?:Double|Int|Bool))? = ((?:true|false)\\b|-?[\\d.]+)", line: line, hunks: hunks) ?? old)
    }

    // what the pattern found in the last commit for a line of the file that changed since, nil when nothing
    private static func before(_ pattern: String, line: Int, hunks: [GitHunk]) -> String? {
        guard let index = hunks.firstIndex(where: { line >= $0.at && line < $0.at + $0.count }),
              let pattern = try? Regex<(Substring, Substring)>(pattern) else { return nil }
        let hunk = hunks[index]
        let lines = hunk.old.count == hunk.count ? [line - hunk.at < hunk.old.count ? hunk.old[line - hunk.at] : nil] : hunk.old.map { Optional($0) }
        // then the changed lines right above and below: the size may have moved among them
        var (first, last) = (index, index)
        while first > 0, hunks[first - 1].at + hunks[first - 1].count == hunks[first].at { first -= 1 }
        while last + 1 < hunks.count, hunks[last].at + hunks[last].count == hunks[last + 1].at { last += 1 }
        let around = hunks[first...last].flatMap(\.old)
        return (lines + around).lazy.compactMap { $0?.firstMatch(of: pattern) }.first.map { String($0.1) }
    }

    // values the Swift files don't have yet, as edits; values: the sizes shown, standard: the code's own
    public static func unsaved(values: [String: Double], standard: [String: Double], places: [String: SizePlace]) -> [NumberEdit] {
        values.keys.sorted().compactMap { key in
            guard let place = places[key] else { return nil }
            let value = place.isWhole ? values[key]!.rounded() : values[key]!
            guard value != standard[key], place.value(place.old) != value, let new = place.written(value) else { return nil }
            return NumberEdit(file: place.file, line: place.line, column: place.column, old: place.old, new: new)
        }
    }
}

private let boolText: Set<String> = ["true", "false"]

// a size as the code writes it: `true` is 1, `false` is 0, and "" is 0 too, as JavaScript's Number reads it
func sizeNumber(_ text: String) -> Double { text == "true" ? 1 : text == "false" || text.isEmpty ? 0 : Double(text) ?? .nan }

// a size as it is written into the code: at most 6 decimals, without a trailing .0, as JavaScript writes numbers
public func numberText(_ value: Double) -> String {
    let rounded = (value * 1e6).rounded() / 1e6
    if rounded == rounded.rounded(), abs(rounded) < 1e15 { return String(Int64(rounded)) }
    return "\(rounded)"
}
