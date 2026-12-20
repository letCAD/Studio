// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "code2CAD",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "c2c", targets: ["Command"]),
        .library(name: "Code2CAD", targets: ["Code2CAD"]),
        .library(name: "Shapes", targets: ["Shapes"]),
    ],
    dependencies: [
        .package(url: "https://github.com/SecondMouseAU/OCCTSwift.git", exact: "4.0.2")
    ],
    targets: [
        // reads the project's comments and code2cad.json, and writes the package that runs it
        .target(name: "Code2CADCore"),
        .executableTarget(name: "Command", dependencies: ["Code2CADCore"]),
        // builds, checks and shows the model; the viewer is read from the source folder, so it is not a resource
        .target(name: "Code2CAD", dependencies: ["Code2CADCore", "Shapes", .product(name: "OCCTSwift", package: "OCCTSwift")], exclude: ["viewer"]),
        // a declarative way to write the model, like SwiftUI. It uses OCCTSwift only, never code2CAD, so it can move to its own package; code2CAD uses its clearance check
        .target(name: "Shapes", dependencies: [.product(name: "OCCTSwift", package: "OCCTSwift")]),
        .testTarget(name: "ShapesTests", dependencies: ["Shapes", .product(name: "OCCTSwift", package: "OCCTSwift")]),
    ]
)
