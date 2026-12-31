import StudioCore
import Foundation

// Writes changes in the model's files, only where they still say what the page or the Mac app read. What is written
// here is built at once, without waiting for the files to be looked at. All of it is used on the server's queue
struct CodeWriter {
    let builder: Builder
    private var code: ModelCode { builder.code }

    // Swaps numbers for numbers, true for false, an enum's case for another or colours for colours. All of them or none
    func write(_ edits: [NumberEdit]) -> Bool {
        var before: [String: String] = [:]
        var after: [String: [String]] = [:]
        for edit in edits {
            guard edit.swapsValues || Self.swapsColors(edit) || edit.swapsCases(in: code.swiftTexts) else { return false }
            if after[edit.file] == nil {
                guard let text = code.text(edit.file) else { return false }
                before[edit.file] = text
                after[edit.file] = text.components(separatedBy: "\n")
            }
            guard let lines = after[edit.file], lines.indices.contains(edit.line), let line = Self.replaced(edit, in: lines[edit.line]) else { return false }
            after[edit.file]![edit.line] = line
        }
        let done = after.allSatisfy { code.write($1.joined(separator: "\n"), to: $0) }
        if !done { for (name, text) in before { _ = code.write(text, to: name) } }
        builder.codeWritten()
        return done
    }

    private static func swapsColors(_ edit: NumberEdit) -> Bool {
        [edit.old, edit.new].allSatisfy { $0.wholeMatch(of: /#[0-9A-Fa-f]{6}/) != nil }
    }

    private static func replaced(_ edit: NumberEdit, in line: String) -> String? {
        let line = line as NSString, range = NSRange(location: edit.column, length: edit.old.utf16.count)
        guard edit.column >= 0, edit.column <= line.length - range.length, line.substring(with: range) == edit.old else { return nil }
        return line.replacingCharacters(in: range, with: edit.new)
    }

    // lines replaced in a file, only if they are still `remove`
    struct LinesEdit: Decodable {
        let file: String
        let at: Int  // from 0
        let remove, insert: [String]
    }

    // puts lines back as git had them, or undoes that
    func write(_ edit: LinesEdit) -> Bool {
        guard let text = code.text(edit.file) else { return false }
        var lines = text.components(separatedBy: "\n")
        guard edit.at >= 0, edit.at + edit.remove.count <= lines.count, Array(lines[edit.at..<edit.at + edit.remove.count]) == edit.remove else { return false }
        lines.replaceSubrange(edit.at..<edit.at + edit.remove.count, with: edit.insert)
        return write(lines.joined(separator: "\n"), over: text, in: edit.file)
    }

    // a whole file typed in the viewer, saved only if the file still has `old`
    func write(_ new: String, over old: String, in name: String) -> Bool {
        guard code.text(name) == old, code.write(new, to: name) else { return false }
        builder.codeWritten()
        return true
    }

    // Changes to several files, all or none, and only the model's own. parts: the names of parts it changes, for the
    // ones that are shown alone
    func write(_ edits: [FileEdit], parts: [String: String] = [:]) throws {
        // a hole may need letCAD's Parts
        let mine = Set(code.swiftFiles() + [code.config, code.tests, "Package.swift"])
        guard edits.allSatisfy({ $0.before.isEmpty ? isNew($0.file) : mine.contains($0.file) && canRename($0) }) else {
            throw Refusal(.notNow, "A file changed its name in the meantime")
        }
        try apply(edits, in: builder.project.root)
        builder.rename(parts)
        builder.codeWritten()
    }

    // a new file, beside the others. Also in a folder that its last file was just deleted from
    private func isNew(_ file: String) -> Bool {
        let folder = (file as NSString).deletingLastPathComponent
        guard folder == code.folder || folder.hasPrefix(code.folder + "/"), !folder.split(separator: "/").contains("..") else { return false }
        var isFolder: ObjCBool = false
        let isThere = FileManager.default.fileExists(atPath: builder.project.root.appendingPathComponent(folder).path, isDirectory: &isFolder)
        return isThere && isFolder.boolValue && Self.isSwift(file)
    }

    private func canRename(_ edit: FileEdit) -> Bool {
        guard let to = edit.to else { return true }
        return edit.file != "Package.swift" && edit.file.hasSuffix(".swift") && Self.isSwift(to)
            && (to as NSString).deletingLastPathComponent == (edit.file as NSString).deletingLastPathComponent
    }

    private static func isSwift(_ file: String) -> Bool { (file as NSString).lastPathComponent.wholeMatch(of: /\w+\.swift/) != nil }
}
