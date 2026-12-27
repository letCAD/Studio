import Foundation

// Which model is asked, for all projects: in the person's Library, not in the project. The key isn't here, see AskKey
public struct AskSettings: Codable, Sendable, Equatable {
    public var provider = AskProvider.all[0].id
    public var models: [String: String] = [:]  // by provider, where it isn't the one it starts with
    public var address: String?  // of AskProvider.own
    public var thinking: AskProvider.Thinking?  // nil: as little as it can

    public init() {}

    public var chosen: AskProvider {
        var found = AskProvider.all.first { $0.id == provider } ?? AskProvider.all[0]
        if let model = models[found.id], !model.isEmpty { found.model = model }
        if found.id == AskProvider.own, let address { found.address = address }
        return found
    }

    public static var file: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("code2CAD/ask.json")
    }

    public static func load(_ file: URL = file) -> AskSettings {
        (try? JSONDecoder().decode(AskSettings.self, from: Data(contentsOf: file))) ?? AskSettings()
    }

    public func save(_ file: URL = file) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
    }
}

#if !os(Linux)
// The person's key, in the macOS Keychain. One for each address, so that a changed address never gets another one's key.
// macOS's own `security` keeps and reads it: the viewer's server is compiled anew with each project, and the Keychain
// would ask for permission every time. The key is given to it on its input, where other programs can't see it
public enum AskKey {
    // for the page
    public static let place = "in this Mac’s Keychain"
    static let service = "letCAD Studio AI key"

    // what is wrong with one that was typed or pasted
    public static func isPlausible(_ key: String) -> Bool { key.wholeMatch(of: /[!-~]{4,1000}/) != nil }

    // keychain: a file of its own, for the tests
    public static func save(_ key: String, for address: String, keychain: String? = nil) throws {
        guard isPlausible(key) else { throw AskProblem("That doesn't look like a key: it has spaces or special characters") }
        let hex = key.utf8.map { String(format: "%02x", $0) }.joined()
        let place = keychain.map { " \"\($0)\"" } ?? ""
        _ = security(["-i"], input: "add-generic-password -U -s \"\(service)\" -a \"\(address)\" -X \(hex)\(place)\n")
        guard read(for: address, keychain: keychain) == key else { throw AskProblem("The key couldn't be saved in the Keychain") }
    }

    public static func read(for address: String, keychain: String? = nil) -> String? {
        let found = security(["find-generic-password", "-s", service, "-a", address, "-w"] + (keychain.map { [$0] } ?? []))
        guard found.status == 0 else { return nil }
        let key = found.output.trimmingCharacters(in: .newlines)
        return key.isEmpty ? nil : key
    }

    // only asks whether there is one
    public static func exists(for address: String, keychain: String? = nil) -> Bool {
        security(["find-generic-password", "-s", service, "-a", address] + (keychain.map { [$0] } ?? [])).status == 0
    }

    public static func remove(for address: String, keychain: String? = nil) {
        _ = security(["delete-generic-password", "-s", service, "-a", address] + (keychain.map { [$0] } ?? []))
    }

    private static func security(_ arguments: [String], input: String? = nil) -> (status: Int32, output: String) {
        let process = Process(), output = Pipe(), given = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = given
        guard (try? process.run()) != nil else { return (-1, "") }
        if let input { try? given.fileHandleForWriting.write(contentsOf: Data(input.utf8)) }
        try? given.fileHandleForWriting.close()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (process.terminationStatus, text)
    }
}
#else
// The person's key, on Linux: in a file only they can read, beside the settings, since not every computer has a keyring.
// One for each address, so that a changed address never gets another one's key
public enum AskKey {
    public static let place = "in a file on this computer that only you can read"
    private static let lock = NSLock()

    // what is wrong with one that was typed or pasted
    public static func isPlausible(_ key: String) -> Bool { key.wholeMatch(of: /[!-~]{4,1000}/) != nil }

    // keychain: another file, for the tests
    public static func save(_ key: String, for address: String, keychain: String? = nil) throws {
        guard isPlausible(key) else { throw AskProblem("That doesn't look like a key: it has spaces or special characters") }
        try change(keychain) { $0[address] = key }
    }

    public static func read(for address: String, keychain: String? = nil) -> String? { lock.withLock { all(keychain)[address] } }
    public static func exists(for address: String, keychain: String? = nil) -> Bool { read(for: address, keychain: keychain) != nil }
    public static func remove(for address: String, keychain: String? = nil) { try? change(keychain) { $0[address] = nil } }

    private static func file(_ given: String?) -> URL {
        given.map { URL(fileURLWithPath: $0) } ?? AskSettings.file.deletingLastPathComponent().appendingPathComponent("keys.json")
    }
    private static func all(_ given: String?) -> [String: String] {
        (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: file(given)))) ?? [:]
    }

    private static func change(_ given: String?, _ edit: (inout [String: String]) -> Void) throws {
        try lock.withLock {
            let file = file(given), files = FileManager.default
            var keys = all(given)
            edit(&keys)
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            // private from the start, and never half written
            let new = file.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString)")
            guard files.createFile(atPath: new.path, contents: try JSONEncoder().encode(keys), attributes: [.posixPermissions: 0o600]),
                  rename(new.path, file.path) == 0 else {
                try? files.removeItem(at: new)
                throw AskProblem("The key couldn't be saved in \(file.path)")
            }
        }
    }
}
#endif
