import Foundation

// what the person chose, for the page; neither when they cancelled
public struct ChosenFolder: Encodable, Sendable {
    public var path: String?
    public var problem: String?
}

// the computer's own folder picker, in front of the browser: a page can't tell a folder's path. Waits for the answer
public func chooseFolder() -> ChosenFolder {
    let title = "Choose a project folder"
    #if os(Linux)
    // the picker of GNOME and most others, and KDE's
    let zenity = Desktop.program("zenity").map { ($0, ["--file-selection", "--directory", "--title", title]) }
    let kdialog = Desktop.program("kdialog").map { ($0, ["--title", title, "--getexistingdirectory", NSHomeDirectory()]) }
    guard let (program, arguments) = Desktop.isKDE ? kdialog ?? zenity : zenity ?? kdialog else {
        return ChosenFolder(problem: "To choose a folder in a window, install zenity or kdialog. Or start Studio with the folder: letcad ~/my-model")
    }
    return ChosenFolder(path: answer(program, arguments))
    #else
    return ChosenFolder(path: answer("/usr/bin/osascript", ["-e", "activate", "-e", "POSIX path of (choose folder with prompt \"\(title)\")"]))
    #endif
}

private func answer(_ program: String, _ arguments: [String]) -> String? {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: program)
    process.arguments = arguments
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return nil }
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return process.terminationStatus == 0 ? String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) : nil
}
