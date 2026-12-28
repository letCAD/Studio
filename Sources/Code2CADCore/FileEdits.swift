#if canImport(CryptoKit)
import CryptoKit
#endif
import Foundation

// A change to several files of a model that is made whole or not at all: words replaced, files renamed, new or gone. It is worked out
// from what the files said, and only applied while they still say exactly that, so nothing typed meanwhile is written over.
// Turned round it is its own undo, back to the same bytes
public struct FileEdit: Codable, Sendable, Equatable {
    public struct Change: Codable, Sendable, Equatable {
        public var at: Int  // UTF-8, from 0
        public var old, new: String
        public init(at: Int, old: String, new: String) { (self.at, self.old, self.new) = (at, old, new) }
    }
    public var file: String  // from the package's folder: "Sources/bottle/Cap.swift"
    public var to: String?  // its new name, in the same folder
    public var changes: [Change]
    public var before, after: String  // fingerprints of the whole file, empty where there is none: before a new one, after one that goes

    public init(file: String, to: String? = nil, text: String, changes: [Change]) {
        let changes = changes.sorted { $0.at < $1.at }
        (self.file, self.to, self.changes) = (file, to, changes)
        before = Self.fingerprint(Data(text.utf8))
        after = Self.fingerprint(Self.replace(changes, in: Data(text.utf8)) ?? Data())
    }

    public init(new file: String, text: String) {
        (self.file, changes, before, after) = (file, [Change(at: 0, old: "", new: text)], "", Self.fingerprint(Data(text.utf8)))
    }

    public var reversed: FileEdit {
        var other = self, moved = 0
        for i in changes.indices {
            other.changes[i] = Change(at: changes[i].at + moved, old: changes[i].new, new: changes[i].old)
            moved += changes[i].new.utf8.count - changes[i].old.utf8.count
        }
        (other.before, other.after) = (after, before)
        if let to { (other.file, other.to) = (to, file) }
        return other
    }

    public func applied(to text: String) -> String? { Self.replace(changes, in: Data(text.utf8)).map { String(decoding: $0, as: UTF8.self) } }

    public static func fingerprint(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    // nil when a word isn't where it was
    static func replace(_ changes: [Change], in data: Data) -> Data? {
        let bytes = [UInt8](data)
        var out = Data(), at = 0
        for change in changes {
            let end = change.at + change.old.utf8.count
            guard change.at >= at, end <= bytes.count, bytes[change.at..<end].elementsEqual(change.old.utf8) else { return nil }
            out += bytes[at..<change.at]
            out += Data(change.new.utf8)
            at = end
        }
        return out + bytes[at...]
    }
}

public enum FileEditProblem: Error, Equatable, CustomStringConvertible {
    case changed(String)  // the file isn't what the edit was made from, or it's gone
    case exists(String)
    case failed(String)
    public var description: String {
        switch self {
        case .changed(let file): "\(name(file)) changed in the meantime"
        case .exists(let file): "There is already a \(name(file))"
        case .failed(let text): text
        }
    }
    private func name(_ file: String) -> String { (file as NSString).lastPathComponent }
}

// all of them or none: what was done is put back when one can't be
public func apply(_ edits: [FileEdit], in root: URL) throws {
    let files = FileManager.default
    var work: [(edit: FileEdit, from: URL, to: URL?, old: Data, new: Data)] = [], added: [(file: URL, text: Data)] = [], gone: [(file: URL, text: Data)] = []
    for edit in edits {
        let from = root.appendingPathComponent(edit.file), to = edit.to.map { root.appendingPathComponent($0) }
        if edit.before.isEmpty {
            guard !files.fileExists(atPath: from.path) else { throw FileEditProblem.exists(edit.file) }
            guard let new = FileEdit.replace(edit.changes, in: Data()), FileEdit.fingerprint(new) == edit.after else { throw FileEditProblem.changed(edit.file) }
            added.append((from, new))
            continue
        }
        if edit.after.isEmpty {
            guard let old = try? Data(contentsOf: from), FileEdit.fingerprint(old) == edit.before else { throw FileEditProblem.changed(edit.file) }
            gone.append((from, old))
            continue
        }
        guard let old = try? Data(contentsOf: from), FileEdit.fingerprint(old) == edit.before,
              let new = FileEdit.replace(edit.changes, in: old), FileEdit.fingerprint(new) == edit.after else { throw FileEditProblem.changed(edit.file) }
        // Cup.swift is there already when it is to be CUP.swift, on a disk that doesn't tell them apart
        if let to, files.fileExists(atPath: to.path), !isSame(from, to) { throw FileEditProblem.exists(edit.to!) }
        work.append((edit, from, to, old, new))
    }
    var undo: [() throws -> Void] = []
    do {
        for item in added {
            try item.text.write(to: item.file, options: .withoutOverwriting)
            undo.append { try files.removeItem(at: item.file) }
        }
        for item in work {
            var place = item.from
            if let to = item.to {
                try move(item.from, to)
                undo.append { try move(to, item.from) }
                place = to
            }
            guard item.new != item.old else { continue }
            try item.new.write(to: place, options: .atomic)
            undo.append { [place] in try item.old.write(to: place, options: .atomic) }
        }
        for item in gone {
            try files.removeItem(at: item.file)
            undo.append { try item.text.write(to: item.file, options: .withoutOverwriting) }
        }
    } catch {
        var stuck = false
        for step in undo.reversed() { do { try step() } catch { stuck = true } }
        if stuck { throw FileEditProblem.failed("The files could only be changed in part: \(error.localizedDescription)") }
        throw error as? FileEditProblem ?? .failed("The files can't be changed: \(error.localizedDescription)")
    }
}

private func isSame(_ a: URL, _ b: URL) -> Bool {
    var x = stat(), y = stat()
    return lstat(a.path, &x) == 0 && lstat(b.path, &y) == 0 && x.st_ino == y.st_ino && x.st_dev == y.st_dev
}

private func moveUnlessThere(_ from: String, _ to: String) -> Int32 {
    #if os(Linux)
    // a second name for the file, which fails when there is one already, then without the first. Only disks without such
    // names, like a USB stick's, are asked in two steps
    if link(from, to) == 0 { return unlink(from) }
    guard errno == EPERM || errno == ENOTSUP || errno == EISDIR else { return -1 }
    if access(to, F_OK) == 0 {
        errno = EEXIST
        return -1
    }
    return rename(from, to)
    #else
    return renamex_np(from, to, UInt32(RENAME_EXCL))
    #endif
}

// never over another file, also one that appeared just now
private func move(_ from: URL, _ to: URL) throws {
    let done = isSame(from, to) ? rename(from.path, to.path) : moveUnlessThere(from.path, to.path)
    guard done == 0 else {
        throw errno == EEXIST ? FileEditProblem.exists(to.lastPathComponent) : FileEditProblem.failed(String(cString: strerror(errno)))
    }
}
