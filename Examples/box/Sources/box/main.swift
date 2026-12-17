import Foundation
import OCCTSwift

// `swift run box [folder]` writes one STL per part
let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "out")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for (name, shape) in try Model().build(draft: false).parts {
    try Exporter.writeSTL(shape: shape, to: out.appendingPathComponent("\(name).stl"), deflection: 0.02)
    print("\(name): \(mm((shape.volume ?? 0) / 1000)) cm3")
}
