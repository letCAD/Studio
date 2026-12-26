import Foundation

// the person's own browser and file manager
public enum Desktop {
    // shows the page, and doesn't wait for it
    public static func browse(_ address: String) {
        #if os(Linux)
        run("xdg-open", [address])
        #else
        run("open", [address])
        #endif
    }

    // shows the file or folder in the file manager
    public static func reveal(_ file: URL) {
        #if os(Linux)
        // the file managers that can select a file all answer to this; the others open its folder
        let asked = run("dbus-send", ["--session", "--print-reply", "--dest=org.freedesktop.FileManager1", "--type=method_call", "/org/freedesktop/FileManager1",
                                      "org.freedesktop.FileManager1.ShowItems", "array:string:\(file.absoluteString)", "string:"]) { done in
            if !done { run("xdg-open", [file.deletingLastPathComponent().path]) }
        }
        if !asked { run("xdg-open", [file.deletingLastPathComponent().path]) }
        #else
        run("open", ["-R", file.path])
        #endif
    }

    #if os(Linux)
    static var isKDE: Bool { ProcessInfo.processInfo.environment["XDG_CURRENT_DESKTOP"]?.contains("KDE") == true }
    #endif

    // where the program is, looked for in the PATH
    static func program(_ name: String) -> String? {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        return (path.split(separator: ":").map(String.init) + ["/usr/bin"]).map { "\($0)/\(name)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    // false when it can't be started. What it says isn't for the terminal
    @discardableResult private static func run(_ name: String, _ arguments: [String], _ done: (@Sendable (Bool) -> Void)? = nil) -> Bool {
        guard let program = program(name) else { return false }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        if let done { process.terminationHandler = { done($0.terminationStatus == 0) } }
        return (try? process.run()) != nil
    }
}
