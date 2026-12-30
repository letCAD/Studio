import AppKit

// letCAD Studio in the Dock: runs c2c without a terminal, on the page to choose a model, and opens it in the browser.
// Clicking the icon again opens the page again, and quitting stops c2c. `make launcher` builds the app

// the folder this was built from, like c2c itself
let studio = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

@MainActor
final class Launcher: NSObject, NSApplicationDelegate {
    private let process = Process()
    private var port: UInt16 = 8787
    private var said = ""  // the end of what c2c printed, for when it stops
    private var quitting = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        port = freePort(from: 8787)
        process.executableURL = studio.appendingPathComponent(".build/release/c2c")
        process.arguments = ["view", "\(port)", "--choose", "--from", studio.appendingPathComponent("Examples").path]  // it opens the browser when it's ready
        var environment = ProcessInfo.processInfo.environment
        // an app opened from Finder has a short PATH, and c2c runs swift and git
        // the Swift that installed Studio comes first, see `make launcher`
        let swift = Bundle.main.object(forInfoDictionaryKey: "StudioSwift") as? String
        let folders = [swift, environment["PATH"], "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"]
        environment["PATH"] = folders.compactMap { $0 }.joined(separator: ":")
        process.environment = environment
        process.currentDirectoryURL = studio
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            let text = String(decoding: data, as: UTF8.self)
            Task { @MainActor in self.said = String((self.said + text).suffix(600)) }
        }
        process.terminationHandler = { _ in
            Task { @MainActor in self.stopped() }
        }
        do {
            try process.run()
        } catch {
            fail("Studio's files aren't in \(studio.path) any more. Install Studio again.")
        }
    }

    // a click on the Dock icon, or opening the app again
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openPage()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        quitting = true
        if process.isRunning { process.interrupt() }  // as Ctrl+C in the terminal
    }

    @objc func openPage() {
        NSWorkspace.shared.open(URL(string: "http://localhost:\(port)")!)
    }

    private func stopped() {
        if !quitting { fail(said.isEmpty ? "It stopped without saying why." : said) }
    }

    private func fail(_ reason: String) {
        let alert = NSAlert()
        alert.messageText = "letCAD Studio stopped"
        alert.informativeText = reason
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
        NSApp.terminate(nil)
    }
}

// the first port from this one that nothing listens on
func freePort(from first: UInt16) -> UInt16 {
    for port in first..<first + 20 {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(descriptor) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = port.bigEndian
        let answers = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 }
        }
        if !answers { return port }
    }
    return first
}

let app = NSApplication.shared
let launcher = Launcher()
app.delegate = launcher
app.setActivationPolicy(.regular)

let menu = NSMenu()
let open = NSMenuItem(title: "Open in Browser", action: #selector(Launcher.openPage), keyEquivalent: "o")
open.target = launcher
menu.addItem(open)
menu.addItem(.separator())
menu.addItem(NSMenuItem(title: "Quit letCAD Studio", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
let item = NSMenuItem()
item.submenu = menu
let bar = NSMenu()
bar.addItem(item)
app.mainMenu = bar
app.run()
