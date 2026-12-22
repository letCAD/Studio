// swift-tools-version: 6.1
import PackageDescription

// the DSL has its own repository. LETCAD_HOME uses a checkout of it instead, to change both together; the folder must be called letCAD
let letcad: Package.Dependency = Context.environment["LETCAD_HOME"].map { .package(name: "letCAD", path: $0) }
    ?? .package(url: "https://github.com/letCAD/letCAD.git", branch: "main")

let package = Package(
    name: "code2CAD",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "c2c", targets: ["Command"]),
        // the Mac app: `swift run code2CADApp`, or `make app` for code2CAD.app
        .executable(name: "code2CADApp", targets: ["App"]),
        .library(name: "Code2CAD", targets: ["Code2CAD"]),
    ],
    dependencies: [
        // our frozen copy of OCCTSwift 4.0.2, the same one letCAD uses
        .package(url: "https://github.com/letCAD/OCCTSwift.git", exact: "4.0.2-letcad.1"),
        letcad,
    ],
    targets: [
        // reads the project's comments and code2cad.json, and writes the package that runs it. Its Viewer folder is what
        // both viewers show, worked out once: the browser page asks the server for it, the Mac app calls it directly
        .target(name: "Code2CADCore"),
        .executableTarget(name: "Command", dependencies: ["Code2CADCore"]),
        // a native SwiftUI viewer: it runs c2c's viewer server for each window and draws with SceneKit, without OpenCascade of its own
        .executableTarget(name: "App", dependencies: ["Code2CADCore"], exclude: ["Info.plist"], swiftSettings: [.swiftLanguageMode(.v5)]),
        // builds, checks and shows the model; the viewer is read from the source folder, so it is not a resource. It uses letCAD's clearance check
        .target(name: "Code2CAD", dependencies: ["Code2CADCore", .product(name: "LetCAD", package: "letCAD"), .product(name: "OCCTSwift", package: "OCCTSwift")], exclude: ["viewer"]),
        .testTarget(name: "Code2CADCoreTests", dependencies: ["Code2CADCore"]),
        .testTarget(name: "Code2CADTests", dependencies: ["Code2CAD", "Code2CADCore", .product(name: "OCCTSwift", package: "OCCTSwift")]),
    ]
)
