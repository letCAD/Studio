import Foundation
import OCCTSwift

// `swift run controller [folder]` writes one STL per part to folder/stl, without code2CAD
let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "out")
let stl = out.appendingPathComponent("stl")  // STL files in out/stl, like c2c build
try FileManager.default.createDirectory(at: stl, withIntermediateDirectories: true)
let assembly = try Model().build(draft: false)
for note in assembly.notes { print(note) }
for (name, shape) in assembly.parts {
    try Exporter.writeSTL(shape: shape, to: stl.appendingPathComponent("\(name).stl"), deflection: 0.02)
}
