import Code2CADCore
import Foundation

// What the viewer downloads of a build for a slicer, made from its STLs when it's asked for. A new colour in the code
// repaints the model without a build, so the 3MFs in the build's folder can have the old one. And one STL of all printed
// parts, plate.stl, laid out as plate.3mf, isn't written by a build. nil for any other file, and for what the build hasn't
func currentExport(_ file: URL, colors: [ColorMark]) -> Data? {
    let parent = file.deletingLastPathComponent(), name = file.deletingPathExtension().lastPathComponent
    let isPlate = file.lastPathComponent == plateFile || file.lastPathComponent == "plate.stl"
    guard isPlate || file.pathExtension == "3mf",
          let report = try? JSONDecoder().decode(Report.self, from: Data(contentsOf: (isPlate ? parent : parent.deletingLastPathComponent()).appendingPathComponent("report.json"))) else { return nil }
    let painted = report.partColors(colors)
    func item(_ part: Report.Part) -> ThreeMF.Item? { painted[part.name].flatMap { try? plateItem(part, in: isPlate ? parent : parent.deletingLastPathComponent(), color: $0) } }
    guard isPlate else {
        guard FileManager.default.fileExists(atPath: file.path), let item = report.parts.first(where: { $0.name == name }).flatMap(item) else { return nil }
        return ThreeMF.write(title: name, [item])
    }
    // a draft has no threads, and a focused build only some of the parts
    let items = report.parts.compactMap(item)
    guard !report.draft, report.focus == nil, !items.isEmpty, items.count == report.parts.count else { return nil }
    return file.pathExtension == "stl" ? ThreeMF.stl(items) : ThreeMF.write(title: report.title, items)
}
