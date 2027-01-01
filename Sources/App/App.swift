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

// the window in front's model, for the menus
struct WorkspaceKey: FocusedValueKey {
    typealias Value = Workspace
}

extension FocusedValues {
    var workspace: Workspace? {
        get { self[WorkspaceKey.self] }
        set { self[WorkspaceKey.self] = newValue }
    }
}

struct AppCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.workspace) private var workspace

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
        CommandGroup(replacing: .saveItem) {
            Button("Save") { workspace?.save() }
                .keyboardShortcut("s")
                .disabled(workspace?.unsaved != true)
            Button("Revert File") { workspace?.revert() }
                .disabled(workspace?.unsaved != true)
        }
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { step(back: true) }
                .keyboardShortcut("z")
            Button("Redo") { step(back: false) }
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .importExport) {
            Menu("Export") {
                Button("3MF for Printing…") { workspace?.export(.print) }
                Button("STEP for CAD…") { workspace?.export(.cad) }
                Button("STL…") { workspace?.export(.stl) }
            }
            .disabled(workspace?.engine?.report == nil)
            Button("Export All Files…") { workspace?.exportAll() }
                .keyboardShortcut("e")
                .disabled(workspace?.engine?.report == nil)
        }
        CommandMenu("Model") {
            Button("Rebuild") { workspace?.rebuild() }
                .keyboardShortcut("r")
            Button("Fit the Model") { workspace?.resetCamera() }
                .keyboardShortcut("0")
            Button(workspace?.showCode == false ? "Show Code" : "Hide Code") { workspace?.showCode.toggle() }
                .keyboardShortcut("0", modifiers: [.command, .option])
            Button(workspace?.showSide == false ? "Show Left Panel" : "Hide Left Panel") { workspace?.showSide.toggle() }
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
