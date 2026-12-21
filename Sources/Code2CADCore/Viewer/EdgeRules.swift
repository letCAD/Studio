import Foundation

// ⌥-click an edge or a face of the model: the rounding or chamfer the caret is in gets the edge rule that takes it.
// This finds that `.rounded(…)` or `.chamfered(…)` call in the code, and where the rule goes in it.
// Positions are UTF-16 offsets from 0, as the browser's textarea and AppKit's text views count them.
public enum EdgeRules {
    public struct Call: Codable, Sendable, Equatable {
        public let start: Int  // the dot
        public let name: Int  // where `rounded` starts
        public let open, close: Int  // the parentheses
        public let args: [[Int]]  // each argument at the top level, [from, to]
        public let line: Int  // of the name, from 1
    }

    public struct Edit: Codable, Sendable, Equatable {
        public let from, to: Int
        public let insert: String
        public var inCall = true  // false when it goes at the caret, so the next click replaces it there
    }

    // the call the caret is in, else the one on the caret's line, else one that spans the line
    public static func call(in text: String, at caret: Int) -> Call? {
        let found = calls(text)
        if let inside = found.last(where: { caret > $0.open && caret <= $0.close }) { return inside }
        let t = Units(text)
        var lineStart = caret - 1
        while lineStart >= 0, lineStart < t.count, !t.is(lineStart, "\n") { lineStart -= 1 }
        lineStart += 1
        var lineEnd = caret
        while lineEnd < t.count, !t.is(lineEnd, "\n") { lineEnd += 1 }
        return found.first { $0.start >= lineStart && $0.start <= lineEnd } ?? found.first { $0.start < lineStart && $0.close >= lineStart }
    }

    public static func calls(_ text: String) -> [Call] {
        let t = Units(text)
        var out: [Call] = []
        for m in text.matches(of: /\.(rounded|chamfered)\s*\(/) {
            let start = text.utf16Offset(of: m.range.lowerBound)
            let open = text.utf16Offset(of: m.range.upperBound) - 1
            let close = closing(t, open)
            guard close >= 0 else { continue }
            let line = text[..<m.range.lowerBound].reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
            out.append(Call(start: start, name: start + 1, open: open, close: close, args: split(t, open + 1, close), line: line))
        }
        return out
    }

    // the edit that writes `rule` into the call that starts at `call`, in its `edges:` or as a new last argument;
    // without that call, over `selection`: the caret, or the rule written there by the click before
    public static func edit(_ text: String, rule: String, call start: Int?, selection: [Int]) -> Edit {
        let t = Units(text)
        if let start, let call = calls(text).first(where: { $0.start == start }) {
            let argument = { (a: [Int]) in text.slice(utf16: a[0], a[1]) }
            if let edges = call.args.first(where: { argument($0).firstMatch(of: /^\s*edges\s*:/) != nil }) {
                let value = argument(edges)
                let colon = value.utf16Offset(of: value.firstIndex(of: ":")!) + 1
                let trimmed = trimEnd(value)
                // keeps a line break before the parenthesis
                return Edit(from: edges[0] + colon, to: edges[1], insert: " " + rule + value.slice(utf16: trimmed.utf16.count, value.utf16.count))
            }
            if let first = call.args.first, argument(first).firstMatch(of: /^\s*\[/) == nil, let last = call.args.last {
                let value = argument(last), trimmed = trimEnd(value)
                let at = trimmed.utf16.count == value.utf16.count ? last[1] : last[0] + trimmed.utf16.count
                return Edit(from: at, to: at, insert: ", edges: \(rule)")
            }
        }
        let from = min(max(0, selection.first ?? 0), t.count), to = min(max(from, selection.count > 1 ? selection[1] : from), t.count)
        return Edit(from: from, to: to, insert: rule, inCall: false)
    }

    // the parenthesis that closes the one at `open`, past strings and comments
    static func closing(_ t: Units, _ open: Int) -> Int {
        var depth = 0
        var i = open
        while i < t.count {
            if t.is(i, "\"") {
                i += 1
                while i < t.count, !t.is(i, "\""), !t.is(i, "\n") { i += t.is(i, "\\") ? 2 : 1 }
            } else if t.is(i, "/"), t.is(i + 1, "/") {
                while i < t.count, !t.is(i, "\n") { i += 1 }
            } else if t.is(i, "(") || t.is(i, "[") || t.is(i, "{") {
                depth += 1
            } else if t.is(i, ")") || t.is(i, "]") || t.is(i, "}") {
                depth -= 1
                if depth == 0 { return i }
            }
            i += 1
        }
        return -1
    }

    // the arguments between from and to, split at the commas outside brackets
    static func split(_ t: Units, _ from: Int, _ to: Int) -> [[Int]] {
        var args: [[Int]] = []
        var depth = 0, start = from
        var i = from
        while i < to {
            if t.is(i, "\"") {
                i += 1
                while i < to, !t.is(i, "\"") { i += t.is(i, "\\") ? 2 : 1 }
            } else if t.is(i, "(") || t.is(i, "[") || t.is(i, "{") {
                depth += 1
            } else if t.is(i, ")") || t.is(i, "]") || t.is(i, "}") {
                depth -= 1
            } else if t.is(i, ","), depth == 0 {
                args.append([start, i])
                start = i + 1
            }
            i += 1
        }
        let rest = String(decoding: t.u[min(start, to)..<to], as: UTF16.self)
        if !rest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { args.append([start, to]) }
        return args
    }

    static func trimEnd(_ s: String) -> String {
        String(s.reversed().drop { $0.isWhitespace }.reversed())
    }
}
