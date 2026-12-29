import Foundation

// A JSON file as a tree with where each value is, so that entries can be taken out with the rest left as it was written.
// Like JSONText, only for JSON that has been read before
struct JSONNode {
    enum Kind { case object, list, text(String), other }
    let kind: Kind
    let start, end: Int  // UTF-8
    let entries: [(key: String?, start: Int, value: JSONNode)]  // start: of the key, or of the value in a list

    subscript(key: String) -> JSONNode? { entries.first { $0.key == key }?.value }
    var text: String? { if case .text(let value) = kind { value } else { nil } }

    static func parse(_ text: String) -> JSONNode {
        let bytes = Array(text.utf8)
        var at = 0
        func skip() { while at < bytes.count, [0x20, 0x09, 0x0a, 0x0d, 0xef, 0xbb, 0xbf].contains(bytes[at]) { at += 1 } }
        func string() -> String {
            let start = at
            at += 1
            while at < bytes.count, bytes[at] != UInt8(ascii: "\"") { at += bytes[at] == UInt8(ascii: "\\") ? 2 : 1 }
            at = min(at + 1, bytes.count)
            return (try? JSONDecoder().decode([String].self, from: Data([UInt8(ascii: "[")] + bytes[start..<at] + [UInt8(ascii: "]")])))?.first ?? ""
        }
        func value() -> JSONNode {
            skip()
            let start = at
            guard at < bytes.count else { return JSONNode(kind: .other, start: at, end: at, entries: []) }
            if bytes[at] == UInt8(ascii: "\"") {
                let text = string()
                return JSONNode(kind: .text(text), start: start, end: at, entries: [])
            }
            if bytes[at] == UInt8(ascii: "{") || bytes[at] == UInt8(ascii: "[") {
                let isObject = bytes[at] == UInt8(ascii: "{"), close = UInt8(ascii: isObject ? "}" : "]")
                var entries: [(String?, Int, JSONNode)] = []
                at += 1
                while true {
                    skip()
                    guard at < bytes.count, bytes[at] != close else { break }
                    if bytes[at] == UInt8(ascii: ",") { at += 1; continue }
                    let from = at
                    var key: String?
                    if isObject {
                        key = string()
                        skip()
                        at += 1  // the colon
                    }
                    entries.append((key, from, value()))
                }
                at = min(at + 1, bytes.count)
                return JSONNode(kind: isObject ? .object : .list, start: start, end: at, entries: entries)
            }
            while at < bytes.count, !",]} \n\r\t".utf8.contains(bytes[at]) { at += 1 }  // a number, true, false or null
            if at == start { at += 1 }
            return JSONNode(kind: .other, start: start, end: at, entries: [])
        }
        return value()
    }

    // what to cut so that these entries are gone, with their commas
    func without(_ gone: Set<Int>) -> [Range<Int>] {
        guard !gone.isEmpty else { return [] }
        if gone.count == entries.count { return [start + 1..<end - 1] }
        var cuts: [Range<Int>] = [], i = 0
        while i < entries.count {
            guard gone.contains(i) else { i += 1; continue }
            var next = i
            while next < entries.count, gone.contains(next) { next += 1 }
            cuts.append(next < entries.count ? entries[i].start..<entries[next].start : entries[i - 1].value.end..<entries[next - 1].value.end)
            i = next
        }
        return cuts
    }
}
