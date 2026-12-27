import Foundation

// The files in a model's answer: each whole, in a ```swift Cube.swift block, and `DELETE Lid.swift` for one that goes
public struct AskAnswer: Sendable, Equatable {
    public var text = ""  // what it says around them
    public var files: [String: String] = [:]
    public var deleted: Set<String> = []
    public var problems: [String] = []  // blocks that can't be placed, for the model to put right

    // known: the model's files now, by name from its folder
    public init(_ reply: String, known: Set<String>) {
        var lines = reply.components(separatedBy: "\n")[...], said: [String] = []
        // on a disk that doesn't tell cube.swift from Cube.swift, it is the same file
        func named(_ text: String) -> String? {
            guard let name = text.firstMatch(of: /[\w\/+-]+\.swift\b/).map({ String($0.output) }) else { return nil }
            return known.first { $0.lowercased() == name.lowercased() } ?? (known.first { ($0 as NSString).lastPathComponent.lowercased() == (name as NSString).lastPathComponent.lowercased() }) ?? (name as NSString).lastPathComponent
        }
        while let line = lines.popFirst() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("DELETE "), let name = named(trimmed) {
                if known.contains(name) { deleted.insert(name) }
                continue
            }
            guard trimmed.hasPrefix("```") else { said.append(line); continue }
            var code: [String] = []
            while let next = lines.popFirst(), !next.trimmingCharacters(in: .whitespaces).hasPrefix("```") { code.append(next) }
            // the name belongs beside the fence, but some write it above, or as the first line's comment
            var name = named(trimmed)
            if name == nil, let above = said.lastIndex(where: { !$0.allSatisfy(\.isWhitespace) }), above >= said.count - 2, let found = named(said[above]) {
                name = found
                said.removeSubrange(above...)
            }
            if name == nil, let first = code.first, first.hasPrefix("//") { name = named(first) }
            if name == nil, let type = code.lazy.compactMap({ $0.firstMatch(of: /^struct (\w+)/).map { String($0.1) } }).first { name = named("\(type).swift") }
            guard let name else { problems.append("A code block has no file name. Start it with ```swift Name.swift"); continue }
            guard known.contains(name) || name.wholeMatch(of: /\w+\.swift/) != nil, name.lowercased() != "main.swift" else { problems.append("\(name) can't be a file's name here, use letters and numbers"); continue }
            files[name] = code.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
        }
        deleted.subtract(files.keys)
        text = said.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var isEmpty: Bool { files.isEmpty && deleted.isEmpty }

    // Names of Swift and macOS that a model of a part has no use for: files, programs, the network, memory. The person reads
    // the code before it runs; this only stops what they could overlook, and isn't a sandbox
    private static let refused: Set<String> = [
        "FileManager", "FileHandle", "FileWrapper", "Process", "ProcessInfo", "Pipe", "Bundle", "UserDefaults", "URL", "NSURL", "URLRequest", "URLSession", "URLComponents", "NSURLConnection",
        "InputStream", "OutputStream", "OperationQueue", "DispatchQueue", "DispatchSource", "NotificationCenter", "DistributedNotificationCenter",
        "NSAppleScript", "NSUserAppleScriptTask", "NSTask", "NSClassFromString", "NSSelectorFromString", "NSXPCConnection", "NSData", "NSString", "NSArray", "NSDictionary", "NSKeyedUnarchiver", "XMLParser", "XMLDocument",
        "contentsOf", "toFile", "fileURLWithPath", "filePath", "contentsOfFile", "contentsOfDirectory", "writeToFile", "unsafeBitCast", "withUnsafePointer", "withUnsafeBytes", "withUnsafeMutablePointer", "withUnsafeMutableBytes", "UnsafePointer", "UnsafeMutablePointer",
        "UnsafeRawPointer", "UnsafeMutableRawPointer", "UnsafeBufferPointer", "UnsafeMutableBufferPointer", "OpaquePointer", "Unmanaged", "CommandLine",
        "_silgen_name", "_cdecl", "_extern", "externalMacro", "embed", "dlopen", "dlsym", "popen", "posix_spawn", "posix_spawnp", "execv", "execve", "execl", "execlp", "execvp", "fork", "vfork", "getenv", "setenv", "putenv", "unsetenv",
        "fopen", "freopen", "fputs", "fwrite", "unlink", "rmdir", "mkdir", "chmod", "chown", "symlink", "socket", "syscall", "sysctl", "sysctlbyname", "getaddrinfo", "gethostbyname",
    ]
    private static let calls: Set<String> = ["system", "open", "remove", "rename", "truncate", "connect", "signal", "kill", "exit", "abort", "write", "read", "copyfile", "removefile"]  // words too, so only when they're called

    // What the files use that they shouldn't, and what may be imported. before: the model's files, whose own words are theirs to use
    public static func refusals(_ files: [String: String], before: [String: String], parts: Bool) -> [String] {
        let imports = Set(["LetCAD", "Foundation"] + (parts ? ["Parts"] : []))
        func words(_ text: String) -> Set<String> { Set(text.matches(of: /[A-Za-z_]\w*/).map { String($0.output) }) }
        func imported(_ text: String) -> Set<String> {
            // also `@testable import X`, `import func Darwin.system` and one after a semicolon
            Set(text.matches(of: /(?m)(?:^|;|\*\/)[ \t]*(?:(?:@\w+(?:\([^)]*\))?|public|internal|package|private|fileprivate)\s+)*import\s+(?:(?:struct|class|enum|protocol|typealias|func|let|var)\s+)?`?(\w+)/).map { String($0.1) })
        }
        func called(_ text: String) -> Set<String> { Set(text.matches(of: /(\.?)\b(\w+)`?\s*\(/).filter { $0.1.isEmpty }.map { String($0.2) }) }
        let old = before.values.joined(separator: "\n")
        let (knownWords, knownImports, knownCalls) = (words(old), imported(old), called(old))
        return files.sorted { $0.key < $1.key }.flatMap { name, text in
            // comments are read too: what looks like one to a pattern may not be one to Swift
            let modules = imported(text).subtracting(imports).subtracting(knownImports).sorted()
            let names = words(text).intersection(refused).subtracting(knownWords).sorted() + called(text).intersection(calls).subtracting(knownCalls).sorted().map { "\($0)()" }
            return modules.map { $0 == "Parts" ? "\(name): this project doesn't have the Parts library, draw the holes and screws with LetCAD" : "\(name): \($0) can't be imported, only \(imports.sorted().joined(separator: " and "))" }
                + names.map { "\(name): \($0) can't be used in a model, not even in a comment. Describe only the shape" }
        }
    }
}
