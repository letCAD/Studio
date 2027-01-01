import Foundation

// OpenCascade, letCAD and the viewer, compiled once into one library in Studio's own .build, for every project: a
// project's program is only its own code, and finds the rest there when it runs. `make install` builds it, and the first
// compile that finds Studio's code or Swift changed since builds it again
public struct StudioLibrary: Sendable {
    public static let product = "StudioLibrary"
    private let code2cad: URL
    public init(_ code2cad: URL) { self.code2cad = code2cad }

    // with the modules a model's code is compiled against
    var folder: URL { code2cad.appendingPathComponent(".build/release") }
    // what shows a model that isn't compiled yet, made with the library, see Prebuilt. nil while that has to be built
    var viewer: URL? { name != nil && FileManager.default.isExecutableFile(atPath: program.path) ? program : nil }
    private var program: URL { code2cad.appendingPathComponent(".build/studio-viewer") }
    private var moduleMaps: [URL] {
        let letCAD = Self.letCADHome.map { URL(fileURLWithPath: $0) } ?? code2cad.appendingPathComponent(".build/checkouts/letCAD")
        var maps = [letCAD.appendingPathComponent("Sources/KernelBridge/include")]
        #if os(Linux)
        maps.append(code2cad.appendingPathComponent("Sources/Zlib"))
        #endif
        return maps.map { $0.appendingPathComponent("module.modulemap") }
    }
    // for Swift, to import them: Swift 6.4 puts the modules in that folder, the ones before in its Modules folder
    var importing: [String] { ["-I", folder.path, "-I", folder.appendingPathComponent("Modules").path] + moduleMaps.flatMap { ["-Xcc", "-fmodule-map-file=\($0.path)"] } }
    // What Swift keeps of the modules it imports, such as Foundation and OpenCascade, is the same for every project. So they
    // share it, and a new project compiles in a few seconds. nil when each keeps its own: this user can't write in Studio's
    // folder, or Swift only has its newer way to build, which can't share it
    var modules: URL? {
        let build = code2cad.appendingPathComponent(".build").resolvingSymlinksInPath()  // Swift refuses it by another path
        return FileManager.default.isWritableFile(atPath: build.path) && Self.canShare ? build.appendingPathComponent("project-modules") : nil
    }
    var keeping: [String] { modules.map { ["-module-cache-path", $0.path] } ?? [] }
    // Swift 6.4 builds the newer way unless it's asked not to, and says the older one will go
    static let canShare = ask(["build", "--help"]).contains(/\n\s+native\s+- |\(values:[^)]*\bnative\b/)
    // What it was built with, and when that began. Another one is another library, which its programs are compiled for again.
    // It isn't there while the library is built: what is in the folder then may be of either Swift
    private var mark: URL { code2cad.appendingPathComponent(".build/studio-library.txt") }

    // another one after each build of it
    public var version: String { (try? String(contentsOf: mark, encoding: .utf8)) ?? "" }

    private static let swift = ask(["--version"]).split(separator: "\n").first.map(String.init) ?? ""
    private static func ask(_ arguments: [String]) -> String {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["swift"] + arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
    private static var letCADHome: String? { ProcessInfo.processInfo.environment["LETCAD_HOME"] }
    private var madeWith: String { "\(Self.swift) \(Self.letCADHome ?? "")".trimmingCharacters(in: .whitespaces) }

    public var isBuilt: Bool {
        guard Self.letCADHome == nil, let since = modified(mark),  // a checkout of letCAD may have changed
              (try? String(contentsOf: mark, encoding: .utf8))?.split(separator: "\n").first.map(String.init) == madeWith, isOfThisSwift else { return false }
        return isOfThisCode(since)
    }

    // `make app` and `swift build` in a terminal replace modules here without the mark, maybe with another Swift, whose
    // modules this one can't read. Each says which Swift made it
    private var isOfThisSwift: Bool {
        ["LetCAD", "LetCADNumbers", "StudioCore", "StudioServer"].allSatisfy { name in
            guard let place = [folder, folder.appendingPathComponent("Modules")].map({ $0.appendingPathComponent(name + ".swiftmodule") }).first(where: { modified($0) != nil }) else { return true }
            let inside = (try? FileManager.default.contentsOfDirectory(at: place, includingPropertiesForKeys: nil)) ?? [place]  // one for each processor, or the file itself
            return inside.filter { $0.pathExtension == "swiftmodule" }.allSatisfy { file in
                guard let module = try? Data(contentsOf: file, options: .mappedIfSafe), module.range(of: Data("Swift version ".utf8)) != nil else { return true }
                return module.range(of: Data(Self.swift.utf8)) != nil
            }
        }
    }

    // the library there, by what it was built with and when. nil while it has to be built again; without asking which Swift
    // there is now, which takes a while: what it built still runs, and the next compile asks
    var name: String? {
        guard Self.letCADHome == nil, let since = modified(mark), isOfThisCode(since), let name = try? String(contentsOf: mark, encoding: .utf8) else { return nil }
        return code2cad.path + "\n" + name
    }

    private func isOfThisCode(_ since: Date) -> Bool {
        let parts = ["StudioServer", "StudioCore", "MeshFit", "Sockets", "Thumbnails", "Viewer", "Zlib"].map { code2cad.appendingPathComponent("Sources/\($0)") }
        let code = parts.flatMap { part in
            (FileManager.default.enumerator(at: part, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []).filter { !$0.path.contains("/viewer/") }
        }
        return !(code + ["Package.swift", "Package.resolved"].map(code2cad.appendingPathComponent)).contains { modified($0) ?? .distantPast > since }
    }

    // for a shell, nothing when it's there already
    private var building: String {
        if isBuilt { return "" }
        // with the shell's number: another Studio may be building it too. Swift lets one wait for the other
        let mark = quoted(self.mark.path), part = quoted(self.mark.path + ".part") + ".$$"
        // the formula for Homebrew sets STUDIO_SWIFT_FLAGS, as Swift has to build without its sandbox there
        // the parser is left out of a project's build, not of this package's, see Package.swift
        return "mkdir -p \(quoted(code2cad.path + "/.build")) && { echo \(quoted(madeWith)); date +%s; } > \(part) && rm -f \(mark) && env -u CODE2CAD_HARNESS swift build $STUDIO_SWIFT_FLAGS --package-path \(quoted(code2cad.path)) --configuration release --product \(Self.product) && \(linking) && mv \(part) \(mark) && "
    }

    // Whether a compile failed because another Swift built the library, such as swift.org's beside Xcode's, going by what it
    // said. Then it's forgotten, and the next compile builds it again
    public func isOfAnotherSwift(_ said: String) -> Bool {
        guard said.contains(/compiled module was created by (a different|an older|a newer) version of the compiler|module compiled with Swift [^\n]* cannot be imported by/) else { return false }
        try? FileManager.default.removeItem(at: mark)
        return true
    }

    // a viewer may still run the one before, so that isn't written over
    private var linking: String {
        let source = code2cad.appendingPathComponent("Sources/Viewer/main.swift").path
        let flags = importing + ["-L", folder.path, "-l\(Self.product)", "-Xlinker", "-rpath", "-Xlinker", folder.path]
        let part = quoted(program.path + ".part") + ".$$"
        return "env -u CODE2CAD_HARNESS swiftc -swift-version 6 -o \(part) \(quoted(source)) " + flags.map(quoted).joined(separator: " ") + " && mv -f \(part) \(quoted(program.path))"
    }

    // what builds the library when it has to be, then this program of the project. Stopped, it lets the library finish
    public func compiling(_ product: String, of project: Project) -> [String] {
        ["-c", building + "cd \(quoted(project.harness.path)) && STUDIO_LIBRARY=$(tail -n 1 \(quoted(mark.path))) exec swift build $STUDIO_SWIFT_FLAGS\(modules == nil ? "" : " --build-system native") --product \(quoted(product))"]
    }
    public var alone: [String] { ["-c", building + "true"] }

    private func quoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}
