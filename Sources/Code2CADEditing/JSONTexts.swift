import Foundation

// The texts in a JSON file and where they are, so that one can be changed with the rest left as it was written: its order,
// spaces and lines. Only for JSON that has been read before, so it says nothing of mistakes
struct JSONText {
    let path: [String]  // the keys down to it, "#" for a list's
    let isKey: Bool  // then its path is the object's
    let value: String
    let at: Int  // of what is between its quotes, UTF-8
    let written: String
    let object: Int  // which object a key is in

    static func all(in text: String) -> [JSONText] {
        let bytes = Array(text.utf8)
        var found: [JSONText] = [], at = 0, objects = 0
        func skip() { while at < bytes.count, [0x20, 0x09, 0x0a, 0x0d, 0xef, 0xbb, 0xbf].contains(bytes[at]) { at += 1 } }
        func string(_ path: [String], key: Bool, object: Int) -> String {
            let start = at + 1
            at = start
            while at < bytes.count, bytes[at] != UInt8(ascii: "\"") { at += bytes[at] == UInt8(ascii: "\\") ? 2 : 1 }
            let end = min(at, bytes.count)
            at += 1
            let written = String(decoding: bytes[start..<end], as: UTF8.self)
            let value = (try? JSONDecoder().decode([String].self, from: Data("[\"\(written)\"]".utf8)))?.first ?? written
            found.append(JSONText(path: path, isKey: key, value: value, at: start, written: written, object: object))
            return value
        }
        func value(_ path: [String]) {
            skip()
            guard at < bytes.count else { return }
            switch bytes[at] {
            case UInt8(ascii: "\""): _ = string(path, key: false, object: 0)
            case UInt8(ascii: "{"):
                at += 1
                objects += 1
                let object = objects
                while true {
                    skip()
                    guard at < bytes.count, bytes[at] != UInt8(ascii: "}") else { break }
                    guard bytes[at] == UInt8(ascii: "\"") else { at += 1; continue }  // a comma
                    let key = string(path, key: true, object: object)
                    skip()
                    at += 1  // the colon
                    value(path + [key])
                }
                at += 1
            case UInt8(ascii: "["):
                at += 1
                while true {
                    skip()
                    guard at < bytes.count, bytes[at] != UInt8(ascii: "]") else { break }
                    if bytes[at] == UInt8(ascii: ",") { at += 1 } else { value(path + ["#"]) }
                }
                at += 1
            default:  // a number, true, false or null
                while at < bytes.count, !",]} \n\r\t".utf8.contains(bytes[at]) { at += 1 }
            }
        }
        value([])
        return found
    }
}
