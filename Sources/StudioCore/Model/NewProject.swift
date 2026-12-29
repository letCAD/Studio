import Foundation

// New projects, and Studio's examples: those open as copies, so the ones in Studio's own folder stay as they came, and an
// update of Studio finds them so. A copy keeps its target and code, which is what ReadyExamples knows an example by
public enum NewProject {
    // where they are saved. LETCAD_PROJECTS has them elsewhere
    public static var folder: URL {
        ProcessInfo.processInfo.environment["LETCAD_PROJECTS"].map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath).standardizedFileURL }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("letCAD-Projects")
    }

    public struct Problem: Error, CustomStringConvertible { public let description: String }

    // MARK: - the examples

    public struct Example: Codable, Sendable { public let name, title: String }

    public static func examples(in folder: URL) -> [Example] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { FileManager.default.fileExists(atPath: folder.appendingPathComponent("\($0)/Package.swift").path) }.sorted()
            .map { Example(name: $0, title: $0.prefix(1).uppercased() + $0.dropFirst().replacing("-", with: " ")) }
    }

    // The recent projects without Studio's own examples, opened before they were copied, unless somebody changed one
    public static func recent(code2cad: URL) -> [Recent.Item] {
        let examples = code2cad.appendingPathComponent("Examples").standardizedFileURL, items = Recent.items()
        let own = { (item: Recent.Item) in isInside(URL(fileURLWithPath: item.path), examples) }
        guard items.contains(where: own), let changed = ReadyExamples.git(["status", "--porcelain", "--", "Examples"], in: code2cad) else { return items }
        return items.filter { item in !own(item) || changed.contains("Examples/\(item.path.dropFirst(examples.path.count + 1))/") }
    }

    // The copy of an example to open: the one there while it is still as it came, else a new one beside it
    public static func copy(of example: URL, in folder: URL = folder) throws -> URL {
        let files = FileManager.default, name = example.lastPathComponent, original = contents(of: example)
        for copy in numbered(name, in: folder) {
            if files.fileExists(atPath: copy.path) {
                if contents(of: copy) == original { return copy }
                continue
            }
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            // put in place when it is whole
            let part = folder.appendingPathComponent(".\(name)-\(UUID().uuidString)")
            defer { try? files.removeItem(at: part) }
            try files.createDirectory(at: part, withIntermediateDirectories: false)
            for entry in try files.contentsOfDirectory(atPath: example.path) where !made.contains(entry) {
                try files.copyItem(at: example.appendingPathComponent(entry), to: part.appendingPathComponent(entry))
            }
            try files.moveItem(at: part, to: copy)
            return copy
        }
        fatalError("numbered never ends")
    }

    // what building and the file manager add
    private static let made: Set<String> = [".build", "out", ".swiftpm", ".DS_Store"]

    private static func contents(of folder: URL) -> [String: Data] {
        var found: [String: Data] = [:]
        for path in (try? FileManager.default.subpathsOfDirectory(atPath: folder.path)) ?? [] where !path.split(separator: "/").contains(where: { made.contains(String($0)) }) {
            var isFolder: ObjCBool = false
            let file = folder.appendingPathComponent(path)
            if FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder), !isFolder.boolValue { found[path] = try? Data(contentsOf: file) }
        }
        return found
    }

    // name, name-2, name-3…
    private static func numbered(_ name: String, in folder: URL) -> some Sequence<URL> {
        (1...).lazy.map { folder.appendingPathComponent($0 == 1 ? name : "\(name)-\($0)") }
    }

    // MARK: - a new one

    public static func freeName(in folder: URL = folder) -> String {
        numbered("my-part", in: folder).first { !FileManager.default.fileExists(atPath: $0.path) }!.lastPathComponent
    }

    // a package of one solid, with sizes to drag
    public static func create(_ typed: String, in folder: URL = folder) throws -> URL {
        let words = typed.split { $0.isWhitespace }
        let name = words.joined(separator: "-")
        guard !name.isEmpty else { throw Problem(description: "Give it a name") }
        guard !name.hasPrefix("."), !name.contains(where: { "/\\:".contains($0) }) else { throw Problem(description: "A name can't start with a dot or have / \\ or : in it") }
        let files = FileManager.default, project = folder.appendingPathComponent(name)
        guard !files.fileExists(atPath: project.path) else { throw Problem(description: "There is already a \(name) in \(short(folder))") }

        let (module, type) = codeNames(name)
        let sources = project.appendingPathComponent("Sources/\(module)")
        try files.createDirectory(at: sources, withIntermediateDirectories: true)
        try """
        // swift-tools-version: 6.1
        import PackageDescription

        let package = Package(
            name: "\(module)",
            platforms: [.macOS(.v13)],
            dependencies: [.package(url: "https://github.com/letCAD/letCAD.git", from: "0.2.0")],
            targets: [.target(name: "\(module)", dependencies: [.product(name: "LetCAD", package: "letCAD"), .product(name: "Parts", package: "letCAD")])]
        )

        """.write(to: project.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
        try ".build/\nout/\n".write(to: project.appendingPathComponent(".gitignore"), atomically: true, encoding: .utf8)
        try starter(type).write(to: sources.appendingPathComponent("\(type).swift"), atomically: true, encoding: .utf8)
        return project
    }

    // the box it starts as, until someone changes it
    static func starter(_ type: String) -> String {
        """
        import LetCAD

        struct \(type): Solid {

            var width = 60.0  // 10...200
            var depth = 40.0  // 10...200
            var height = 20.0  // 5...100
            var rounding = 2.0  // 0.5...2.4

            var body: some Solid {
                Box(width, depth, height)
                    .fillet(rounding)
            }
        }

        """
    }

    // "phone hook 2" is the target phonehook2 with the struct PhoneHook2. Neither can be a name its code or Studio's needs
    static func codeNames(_ name: String) -> (module: String, type: String) {
        let plain = (name.applyingTransform(.toLatin, reverse: false) ?? name).folding(options: .diacriticInsensitive, locale: nil)
        let words = plain.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        var type = words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
        if type.first?.isLetter != true { type = "Part" + type }
        if taken.contains(type.lowercased()) { type += "Model" }
        return (type.lowercased(), type)
    }

    // letCAD's types, the modules a project is compiled with, and Swift's names that they use. In small letters, as a Mac's files are named
    private static let taken = Set("""
        arc arch assembly axis bearing box built buttonheadscrew cable circle clash codeline color cone constraint constraintbuilder \
        countersunkscrew cylinder depth edges extruded extrudedupto extrusion faces fit group heatsetinsert hexnut hole iso imported \
        integerliteraltype jst line linearbearing loft material metric modified modifiedprofile once origin outline part partcolor \
        partmaterial parts partsbuilder path pattern picking piece pieces placedprofile plane position profile profilebuilder quantity \
        rectangle revolved screwlength side slot socketheadscrew solid solidbuilder solidcolor sphere stack stroke swept text turn usbc \
        unavailable wallspot walls washer \
        letcad letcadnumbers studioserver studiocore code2cadmodel code2cadsizes code2caddrawn meshfit parallel thumbnails occtswift occtbridge sockets zlib \
        model main design parameter layer view report runner studiolibrary \
        swift foundation glibc darwin dispatch network simd accelerate compression appkit scenekit \
        any anyobject array bool character codable data date decodable dictionary double encodable equatable error float hashable int \
        never optional result self sendable set string type url void
        """.split(separator: " ").map(String.init))

    // with ~ for the home folder
    public static func short(_ folder: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return folder.path.hasPrefix(home + "/") ? "~" + folder.path.dropFirst(home.count) : folder.path
    }
}
