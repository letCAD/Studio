import AppKit
import SwiftUI
import Thumbnails

// A small picture of the model in a folder as its last build left it, as in the browser; the model icon when it was never built
struct ModelPicture: View {
    let folder: URL
    var example = false  // one that comes with the Studio, whose picture does too
    var built = 0  // another number once the model is built again
    @State private var image: NSImage?
    @MainActor private static var kept: [String: NSImage] = [:]  // shown at once when the list is drawn again

    var body: some View {
        ZStack {
            if let image = image ?? Self.kept[folder.path] { Image(nsImage: image).resizable().interpolation(.high) } else { WebIcon.model.foregroundStyle(Theme.dim) }
        }
        .frame(width: 56, height: 42)
        .background(Theme.muted, in: RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
        .task(id: "\(built) \(folder.path)") {
            image = Self.kept[folder.path]
            let drawn = Paths.home.appendingPathComponent("Sources/StudioServer/viewer/examples/\(folder.lastPathComponent).png")
            guard let data = example ? try? Data(contentsOf: drawn) : await Thumbnail.picture(of: folder), let new = NSImage(data: data), !Task.isCancelled else { return }
            Self.kept[folder.path] = new
            image = new
        }
    }
}

// a project in a list: its picture, its name and the folder it is in
struct ProjectRow: View {
    let folder: URL
    var title: String?
    var example = false

    var body: some View {
        HStack(spacing: 10) {
            ModelPicture(folder: folder, example: example)
            VStack(alignment: .leading, spacing: 1) {
                Text(title ?? folder.lastPathComponent).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text)
                Text(example ? folder.lastPathComponent : folder.deletingLastPathComponent().path).font(.system(size: 11.5)).foregroundStyle(Theme.dim).truncationMode(.head)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}
