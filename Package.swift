// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "code2CAD",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "c2c", targets: ["Command"]),
        // the Mac app: `swift run code2CADApp`, or `make app` for code2CAD.app
        .executable(name: "code2CADApp", targets: ["App"]),
        .library(name: "Code2CAD", targets: ["Code2CAD"]),
        .library(name: "Shapes", targets: ["Shapes"]),
        .library(name: "Parts", targets: ["Parts"]),
    ],
    dependencies: [
        .package(url: "https://github.com/SecondMouseAU/OCCTSwift.git", exact: "4.0.2")
    ],
    targets: [
        // reads the project's comments and code2cad.json, and writes the package that runs it. Its Viewer folder is what
        // both viewers show, worked out once: the browser page asks the server for it, the Mac app calls it directly
        .target(name: "Code2CADCore"),
        .executableTarget(name: "Command", dependencies: ["Code2CADCore"]),
        // a native SwiftUI viewer: it runs c2c's viewer server for each window and draws with SceneKit, without OpenCascade of its own
        .executableTarget(name: "App", dependencies: ["Code2CADCore"], exclude: ["Info.plist"], swiftSettings: [.swiftLanguageMode(.v5)]),
        // builds, checks and shows the model; the viewer is read from the source folder, so it is not a resource
        .target(name: "Code2CAD", dependencies: ["Code2CADCore", "Shapes", .product(name: "OCCTSwift", package: "OCCTSwift")], exclude: ["viewer"]),
        // a declarative way to write the model, like SwiftUI. It uses OCCTSwift only, never code2CAD, so it can move to its own package; code2CAD uses its clearance check
        .target(name: "Shapes", dependencies: [.product(name: "OCCTSwift", package: "OCCTSwift")]),
        // standard parts with their real sizes: screws, nuts, inserts, holes, bearings, extrusion, connectors.
        // It uses Shapes only, so it can move to its own package with it
        .target(name: "Parts", dependencies: ["Shapes"]),
        .testTarget(name: "Code2CADCoreTests", dependencies: ["Code2CADCore"]),
        .testTarget(name: "Code2CADTests", dependencies: ["Code2CAD", "Code2CADCore", .product(name: "OCCTSwift", package: "OCCTSwift")]),
        .testTarget(name: "PartsTests", dependencies: ["Parts", "Shapes"]),
        .testTarget(name: "ShapesTests", dependencies: ["Shapes", .product(name: "OCCTSwift", package: "OCCTSwift")]),
    ]
)
