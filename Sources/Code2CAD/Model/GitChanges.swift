import Code2CADCore
import Foundation

// what is different in a folder from the last commit
struct GitChanges {
    let folder: URL

    // lines that differ, counted from 1; deleted: the line the removed ones were after, 0 for the top
    struct Lines: Encodable {
        var added: [Int] = []
        var changed: [Int] = []
        var deleted: [Int] = []
        var hunks: [GitHunk] = []
    }

    // Every uncommitted file by its full path: M changed, A added, U not in git yet, D deleted. nil outside a git repository
    func files() -> [String: String]? {
        guard let root = git("rev-parse", "--show-toplevel")?.trimmingCharacters(in: .whitespacesAndNewlines),
            let status = git("status", "--porcelain=v1", "-z", "--untracked-files=all", "--", ".")
        else { return nil }
        let rootPath = URL(fileURLWithPath: root).resolvingSymlinksInPath().path
        let folderPath = folder.resolvingSymlinksInPath().path
        var changes: [String: String] = [:]
        var entries = status.split(separator: "\0").makeIterator()
        while let entry = entries.next(), entry.count > 3 {
            let code = entry.prefix(2), path = String(entry.dropFirst(3))
            if code.contains("R") || code.contains("C") { _ = entries.next() }  // the old name follows
            // the same spelling of the path as the tree, which may go through a link
            changes[folder.path + (rootPath + "/" + path).dropFirst(folderPath.count)] = Self.letter(code)
        }
        return changes
    }

    private static func letter(_ code: Substring) -> String {
        if code == "??" { return "U" }
        return ["D", "A"].first { code.contains($0) } ?? "M"
    }

    // of each file that has some, by its path from the folder, nil outside a git repository
    func lines() -> [String: Lines]? {
        guard let diff = git("diff", "--no-color", "--no-ext-diff", "-U0", "--relative", "HEAD", "--", ".") else { return nil }
        var lines = Self.read(diff)
        for name in (git("ls-files", "--others", "--exclude-standard", "--", ".") ?? "").split(separator: "\n").map(String.init) {
            let text = (try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)) ?? ""
            lines[name] = Lines(added: Array(1...max(1, text.split(separator: "\n", omittingEmptySubsequences: false).count)))
        }
        return lines
    }

    // a diff without lines around the changes
    static func read(_ diff: String) -> [String: Lines] {
        var lines: [String: Lines] = [:]
        var file: String?
        var inHunk = false
        for line in diff.split(separator: "\n") {
            if line.hasPrefix("diff ") {
                (file, inHunk) = (nil, false)
            } else if !inHunk, line.hasPrefix("+++ ") {
                file = line.hasPrefix("+++ b/") ? String(line.dropFirst(6)) : nil
            } else if inHunk, let file, line.hasPrefix("-") {
                lines[file]!.hunks[lines[file]!.hunks.count - 1].old.append(String(line.dropFirst()))
            } else if line.hasPrefix("@@ "), let file {
                inHunk = true
                lines[file, default: Lines()].add(hunk: line)
            }
        }
        return lines
    }

    private func git(_ arguments: String...) -> String? {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", folder.path] + arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }
}

extension GitChanges.Lines {
    // @@ -from,removed +start,count @@
    fileprivate mutating func add(hunk line: Substring) {
        let parts = line.split(separator: " ")
        guard parts.count > 2 else { return }
        func span(_ text: Substring) -> (start: Int, count: Int) {
            let numbers = text.dropFirst().split(separator: ",").map { Int($0) ?? 0 }
            return (numbers.first ?? 0, numbers.count > 1 ? numbers[1] : 1)
        }
        let removed = span(parts[1]).count, (start, count) = span(parts[2])
        if count == 0 {
            deleted.append(start)
        } else if removed == 0 {
            added += Array(start..<start + count)
        } else {
            changed += Array(start..<start + count)
        }
        hunks.append(GitHunk(at: count == 0 ? start : start - 1, count: count))
    }
}
