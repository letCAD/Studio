import AppKit
import StudioCore
import SwiftUI
import UniformTypeIdentifiers

// letCAD Studio for the Mac: the same models as `c2c` in the browser, shown with SwiftUI and SceneKit.
// Each window runs c2c's viewer server for its model and reads it as the browser page does, so both stay in step.
@main
struct Code2CADApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Welcome to letCAD Studio", id: "welcome") {
            WelcomeView()
        }
        .windowResizability(.contentSize)
        .commands { AppCommands() }

        WindowGroup("Model", for: URL.self) { $folder in
            if let folder {
                ProjectWindow(folder: folder)
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // `swift run` starts it as a plain process: make it a real app, with a Dock icon and menus
        NSApp.setActivationPolicy(.regular)
        if Bundle.main.bundleIdentifier == nil { NSApp.applicationIconImage = NSImage(contentsOfFile: #filePath.replacing("App/App.swift", with: "Launcher/icon.icns")) }
        Theme.wear(UserDefaults.standard.string(forKey: "code2cad.theme").flatMap(Theme.Look.init) ?? .auto)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        Running.stopAll()
    }
}

// The window in front's model, for the menus. macOS 27 only brings an item up to date when its menu is opened: one that was grey
// at first takes no keys until then, and one with SwiftUI's focused value has the model of before. So what has keys is never
// grey, and asks here when it's pressed
@MainActor
final class Front: ObservableObject {
    static let shared = Front()
    @Published private(set) var workspace: Workspace?
    @Published private(set) var shown = MenuState()
    fileprivate private(set) weak var teller: NSView?

    fileprivate func tell(_ workspace: Workspace, _ shown: MenuState, from view: NSView) {
        teller = view
        if self.workspace !== workspace { self.workspace = workspace }
        if self.shown != shown { self.shown = shown }
    }

    fileprivate func forget(_ view: NSView) {
        if teller === view { (teller, workspace, shown) = (nil, nil, MenuState()) }
    }
}

struct MenuState: Equatable {
    var unsaved = false, canExport = false, showCode = true, showSide = true
}

// behind a model's window: tells the menus when it's in front, and what changed
struct InFront: NSViewRepresentable {
    let workspace: Workspace, shown: MenuState

    func makeNSView(context: Context) -> Teller { Teller() }
    func updateNSView(_ view: Teller, context: Context) {
        (view.workspace, view.shown) = (workspace, shown)
        Task { view.tell() }  // not while SwiftUI draws
    }

    final class Teller: NSView {
        var workspace: Workspace?, shown = MenuState()

        override func viewDidMoveToWindow() {
            NotificationCenter.default.removeObserver(self)
            guard window != nil else { return Front.shared.forget(self) }
            NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSWindow.didBecomeMainNotification, object: nil)
            Task { tell() }
        }

        @objc private func moved(_ note: Notification) {
            note.object as? NSWindow === window ? tell() : Front.shared.forget(self)
        }

        func tell() {
            if let workspace, window?.isMainWindow == true || Front.shared.teller === self { Front.shared.tell(workspace, shown, from: self) }  // it may build on behind another app
        }
    }
}

struct AppCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var front = Front.shared
    private var workspace: Workspace? { front.workspace }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New from Template…") { openWindow(id: "welcome") }
                .keyboardShortcut("n")
            Button("Open…") { if let url = Panels.chooseModel() { openWindow(value: url) } }
                .keyboardShortcut("o")
            Menu("Open Recent") {
                ForEach(Recent.list(), id: \.self) { url in
                    Button(url.lastPathComponent) { openWindow(value: url) }
                }
            }
        }
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { step(back: true) }
                .keyboardShortcut("z")
            Button("Redo") { step(back: false) }
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        // not in place of .saveItem: macOS 27 leaves that out of an app without documents
        CommandGroup(replacing: .importExport) {
            Button("Save") { workspace?.save() }
                .keyboardShortcut("s")
            Button("Revert File") { workspace?.revert() }
                .disabled(!front.shown.unsaved)
            Divider()
            Menu("Export") {
                Button("3MF for Printing…") { workspace?.export(.print) }
                Button("STEP for CAD…") { workspace?.export(.cad) }
                Button("STL…") { workspace?.export(.stl) }
            }
            .disabled(!front.shown.canExport)
            Button("Export All Files…") { workspace?.exportAll() }
                .keyboardShortcut("e")
        }
        CommandMenu("Model") {
            Button("Rebuild") { workspace?.rebuild() }
                .keyboardShortcut("r")
            Button("Fit the Model") { workspace?.resetCamera() }
                .keyboardShortcut("0")
            Button(front.shown.showCode ? "Hide Code" : "Show Code") { workspace?.showCode.toggle() }
                .keyboardShortcut("0", modifiers: [.command, .option])
            Button(front.shown.showSide ? "Hide Left Panel" : "Show Left Panel") { workspace?.showSide.toggle() }
                .keyboardShortcut("l", modifiers: [.command, .option])
            Divider()
            Button("Open in Browser") { workspace?.openInBrowser() }
                .keyboardShortcut("b", modifiers: [.command, .shift])
            Button("Open in Xcode") { workspace?.openInXcode() }
                .keyboardShortcut("x", modifiers: [.command, .shift])
            Button("Show in Finder") { workspace?.showInFinder() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
        }
    }

    // typing first, where the caret is, then what was changed with the sliders and the colours
    private func step(back: Bool) {
        if let typing = (NSApp.keyWindow?.firstResponder as? NSTextView)?.undoManager, back ? typing.canUndo : typing.canRedo {
            back ? typing.undo() : typing.redo()
        } else {
            workspace?.step(back: back)
        }
    }
}

enum Panels {
    // a model's folder, a folder holding several, or a Swift file in one
    @MainActor
    static func chooseModel() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.swiftSource, .folder]
        panel.message = "Choose a project folder"
        return panel.runModal() == .OK ? panel.url : nil
    }
}
