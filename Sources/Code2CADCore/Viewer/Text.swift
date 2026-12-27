import Foundation

// Positions in a text counted in UTF-16 units from 0, as the browser page and AppKit's text views count them,
// so an edit worked out here lands at the same place in both viewers.
extension String {
    public func utf16Offset(of index: String.Index) -> Int { utf16.distance(from: utf16.startIndex, to: index) }

    public func index(utf16 offset: Int) -> String.Index {
        utf16.index(utf16.startIndex, offsetBy: Swift.max(0, Swift.min(offset, utf16.count)))
    }

    public func slice(utf16 from: Int, _ to: Int) -> String {
        let a = index(utf16: from), b = index(utf16: Swift.max(from, to))
        return String(self[a..<b])
    }
}

// The text as UTF-16 units, for scanning brackets the way the page did
struct Units {
    let u: [UInt16]
    init(_ text: String) { u = Array(text.utf16) }
    var count: Int { u.count }
    subscript(_ i: Int) -> UInt16 { u[i] }
    func at(_ i: Int) -> Character? { i >= 0 && i < u.count ? Character(Unicode.Scalar(u[i]) ?? " ") : nil }
    func `is`(_ i: Int, _ c: Character) -> Bool { i >= 0 && i < u.count && u[i] == c.utf16.first! }
}
