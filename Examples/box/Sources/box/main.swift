import Foundation
import OCCTSwift

// `swift run box [folder]` writes one STL per part to folder/stl
let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "out")
let stl = out.appendingPathComponent("stl")  // STL files in out/stl, like c2c build
try FileManager.default.createDirectory(at: stl, withIntermediateDirectories: true)
for (name, shape) in try Model().build(draft: false).parts {
    try Exporter.writeSTL(shape: shape, to: stl.appendingPathComponent("\(name).stl"), deflection: 0.02)
    print("\(name): \(mm((shape.volume ?? 0) / 1000)) cm3")
}
