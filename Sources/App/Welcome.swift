import AppKit
import Code2CADCore
import SwiftUI

// The first window: open a project, a recent one, or start from an example. A folder dropped on it opens too.
struct WelcomeView: View {
    @Environment(\.openWindow) private var openWindow
    @State private var recent = Recent.list()
    @State private var targeted = false
    @State private var problem: String?

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: "cube.transparent").font(.system(size: 44)).foregroundStyle(.tint)
                Text("code2CAD").font(.largeTitle.bold())
                Text("Parametric CAD in plain Swift").foregroundStyle(.secondary)
                Spacer().frame(height: 8)
                Button { if let url = Panels.chooseModel() { openWindow(value: url) } } label: {
                    Label("Open a Project…", systemImage: "folder")
                }
                .keyboardShortcut("o")
                Text("Or drop a project folder here").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Text("The browser viewer keeps working too: run c2c in a project folder.").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(28)
            .frame(width: 300, alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .top)

            Divider()

            List {
                if !recent.isEmpty {
                    Section("Recent") {
                        ForEach(recent, id: \.self) { url in
                            row(url.lastPathComponent, url.deletingLastPathComponent().path, "clock") { openWindow(value: url) }
                        }
                    }
                }
                Section("New from a template") {
                    ForEach(Templates.all, id: \.folder) { template in
                        row(template.title, template.folder.lastPathComponent, "square.on.square.dashed") { create(template) }
                    }
                }
            }
            .listStyle(.sidebar)
            .frame(width: 380)
        }
        .frame(height: 440)
        .overlay {
            if targeted { RoundedRectangle(cornerRadius: 10).stroke(Color.accentColor, lineWidth: 3).padding(4) }
        }
        .dropDestination(for: URL.self) { urls, _ in
            urls.forEach { openWindow(value: $0) }
            return !urls.isEmpty
        } isTargeted: { targeted = $0 }
        .onAppear { recent = Recent.list() }
        .alert(problem ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") { problem = nil }
        }
    }

    private func row(_ title: String, _ detail: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
    }

    private func create(_ template: Templates.Template) {
        let panel = NSSavePanel()
        panel.title = "New from \(template.title)"
        panel.nameFieldStringValue = template.folder.lastPathComponent
        panel.prompt = "Create"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let target = panel.url else { return }
        do {
            try Templates.copy(template, to: target)
            openWindow(value: target)
        } catch {
            problem = "Could not create \(target.lastPathComponent): \(error.localizedDescription)"
        }
    }
}

// The examples that come with code2CAD, copied as a new project
enum Templates {
    struct Template {
        let folder: URL
        let title: String
    }

    static var all: [Template] {
        let examples = Paths.home.appendingPathComponent("Examples")
        let folders = (try? FileManager.default.contentsOfDirectory(at: examples, includingPropertiesForKeys: nil)) ?? []
        return folders.filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent("Package.swift").path) }
            .map { folder in
                let title = (try? Config.load(folder))?.title ?? folder.lastPathComponent
                return Template(folder: folder, title: title)
            }
            .sorted { $0.title < $1.title }
    }

    // the example's files without its builds, pointing at this code2CAD folder for Shapes instead of "../.."
    static func copy(_ template: Template, to target: URL) throws {
        let files = FileManager.default
        if files.fileExists(atPath: target.path) { try files.removeItem(at: target) }  // the save panel asked to replace it
        try files.copyItem(at: template.folder, to: target)
        for skipped in [".build", "out", ".swiftpm"] {
            try? files.removeItem(at: target.appendingPathComponent(skipped))
        }
        let manifest = target.appendingPathComponent("Package.swift")
        var text = try String(contentsOf: manifest, encoding: .utf8)
        text = text.replacingOccurrences(of: "path: \"../..\"", with: "path: \"\(Paths.home.path)\"")
        text = text.replacingOccurrences(of: "// for the Shapes library; a project of your own points at the code2CAD repository instead\n", with: "")
        try text.write(to: manifest, atomically: true, encoding: .utf8)
    }
}
