import Foundation
import OCCTSwift

// `swift run controller [folder]` writes one STL per part, without code2CAD
let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "out")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let assembly = try Model().build(draft: false)
for note in assembly.notes { print(note) }
for (name, shape) in assembly.parts {
    try Exporter.writeSTL(shape: shape, to: out.appendingPathComponent("\(name).stl"), deflection: 0.02)
}
