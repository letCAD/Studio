import Foundation

// the targets of the project's own Package.swift, as `swift package dump-package` gives them
public struct PackageInfo: Sendable {
    public struct Target: Sendable {
        public let name: String
        public let folder: URL
        public let library: Bool
        public let locals: [String]  // the package's own targets it uses
        public let products: [String]  // products of other packages it uses
    }

    public let targets: [Target]

    public func target(at folder: URL) -> Target? {
        targets.first { $0.folder.standardizedFileURL.path == folder.standardizedFileURL.path }
    }

    // read once per Package.swift date, a second each time otherwise
    nonisolated(unsafe) private static var cache: [String: (Date, PackageInfo)] = [:]
    private static let lock = NSLock()

    public static func load(_ root: URL) throws -> PackageInfo {
        let manifest = root.appendingPathComponent("Package.swift")
        let date = (try? FileManager.default.attributesOfItem(atPath: manifest.path)[.modificationDate] as? Date) ?? .distantPast
        lock.lock()
        defer { lock.unlock() }
        if let (seen, info) = cache[root.path], seen == date { return info }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["swift", "package", "dump-package", "--package-path", root.path]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw ConfigError("Package.swift in \(root.path) doesn't compile") }
        let info = PackageInfo(try JSONDecoder().decode(Dump.self, from: data), root: root)
        cache[root.path] = (date, info)
        return info
    }

    init(_ dump: Dump, root: URL) {
        let names = Set(dump.targets.map(\.name))
        targets = dump.targets.filter { ["regular", "executable"].contains($0.type) }.map { t in
            var locals: [String] = []
            var products: [String] = []
            for d in t.dependencies {
                if let name = d.target?.first ?? nil { locals.append(name) }
                if let name = d.byName?.first ?? nil { if names.contains(name) { locals.append(name) } else { products.append(name) } }
                if let name = d.product?.first ?? nil { products.append(name) }
            }
            let folder = root.appendingPathComponent(t.path ?? "Sources/\(t.name)").standardizedFileURL
            return Target(name: t.name, folder: folder, library: t.type == "regular", locals: Array(Set(locals)).sorted(), products: Array(Set(products)).sorted())
        }
    }

    struct Dump: Decodable {
        struct Target: Decodable {
            let name: String
            let type: String
            let path: String?
            let dependencies: [Dependency]
        }
        struct Dependency: Decodable {
            let byName: [String?]?
            let target: [String?]?
            let product: [String?]?
        }
        let targets: [Target]
    }
}
