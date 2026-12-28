// swift-tools-version: 6.1
import PackageDescription

// the DSL has its own repository. LETCAD_HOME uses a checkout of it instead, to change both together; the folder must be called letCAD
let letcad: Package.Dependency = Context.environment["LETCAD_HOME"].map { .package(name: "letCAD", path: $0) }
    ?? .package(url: "https://github.com/letCAD/letCAD.git", exact: "0.2.0")

// Changes the structure of the model's code, such as a part's name, with a real Swift parser. It is only in c2c, which the
// viewer's server asks: the server itself is compiled in each project, where only planning for the parser adds a second to
// every build. So a project's build leaves it out, see harnessEnvironment
let isHarness = Context.environment["CODE2CAD_HARNESS"] != nil
let parser: [Package.Dependency] = isHarness ? [] : [.package(url: "https://github.com/swiftlang/swift-syntax.git", exact: "604.0.0")]
// Apple's own frameworks, and what stands in for one of them on Linux. The Mac app and the icon are only for the Mac
#if os(Linux)
let network: [Target.Dependency] = ["Sockets"]
let zip: [Target.Dependency] = ["Zlib"]  // instead of Apple's Compression
let platformTargets: [Target] = [.systemLibrary(name: "Zlib"), .target(name: "Sockets"), .testTarget(name: "SocketsTests", dependencies: ["Sockets", "Code2CADCore"])]
let macProducts: [Product] = []
#else
let network: [Target.Dependency] = []
let zip: [Target.Dependency] = []
let platformTargets: [Target] = [
    // a native SwiftUI viewer: it runs c2c's viewer server for each window and draws with SceneKit, without OpenCascade of its own
    .executableTarget(name: "App", dependencies: ["Code2CADCore"], exclude: ["Info.plist"], swiftSettings: [.swiftLanguageMode(.v5)]),
] + (isHarness ? [] : [
    // the letCAD Studio icon, which runs c2c and opens the browser: `make launcher`
    .executableTarget(name: "Launcher", exclude: ["Info.plist", "icon.icns"]),
])
let macProducts: [Product] = [
    // the Mac app: `swift run code2CADApp`, or `make app` for code2CAD.app
    .executable(name: "code2CADApp", targets: ["App"]),
] + (isHarness ? [] : [.executable(name: "StudioLauncher", targets: ["Launcher"])])
#endif

let editing: [Target] = isHarness ? [] : [
    .target(name: "Code2CADEditing", dependencies: ["Code2CADCore", .product(name: "SwiftSyntax", package: "swift-syntax"), .product(name: "SwiftParser", package: "swift-syntax")]),
    .executableTarget(name: "Command", dependencies: ["Code2CADCore", "Code2CADEditing", "Thumbnails"] + network),
    .testTarget(name: "Code2CADEditingTests", dependencies: ["Code2CADEditing", "Code2CADCore"]),
]

let package = Package(
    name: "code2CAD",
    platforms: [.macOS(.v13)],
    products: (isHarness ? [] : [.executable(name: "c2c", targets: ["Command"])]) + macProducts + [
        .library(name: "Code2CAD", targets: ["Code2CAD"]),
        // what every project's program uses, once for all of them: see StudioLibrary.swift
        .library(name: "StudioLibrary", type: .dynamic, targets: ["Code2CAD"]),
    ],
    dependencies: [
        // our frozen copy of OCCTSwift 4.0.2, the same one letCAD uses
        .package(url: "https://github.com/letCAD/OCCTSwift.git", exact: "4.0.2-letcad.2"),
        letcad,
    ] + parser,
    targets: [
        // reads the project's comments and code2cad.json, and writes the package that runs it. Its Viewer folder is what
        // both viewers show, worked out once: the browser page asks the server for it, the Mac app calls it directly
        .target(name: "Code2CADCore", dependencies: zip),
        // the quick clash check, on the parts' meshes: always optimized, since a project builds this package for debugging.
        // Unsafe flags are allowed as projects depend on this package by its path
        .target(name: "MeshFit", swiftSettings: [.unsafeFlags(["-O"])]),
        // small pictures of the models in a folder, drawn from their last builds, for the lists to choose one from: optimized as MeshFit is
        .target(name: "Thumbnails", dependencies: ["Code2CADCore"], swiftSettings: [.unsafeFlags(["-O"])]),
        // OpenCascade's setting to use every core, which OCCTSwift doesn't pass on; OCCTSwift links OpenCascade
        .target(name: "Parallel", dependencies: [.product(name: "OCCTSwift", package: "OCCTSwift")]),
        // builds, checks and shows the model; the viewer is read from the source folder, so it is not a resource. It uses letCAD's clearance check
        .target(name: "Code2CAD", dependencies: ["Code2CADCore", "MeshFit", "Parallel", "Thumbnails", .product(name: "LetCAD", package: "letCAD"), .product(name: "Parts", package: "letCAD"), .product(name: "OCCTSwift", package: "OCCTSwift")] + network, exclude: ["viewer"]),
        .testTarget(name: "Code2CADCoreTests", dependencies: ["Code2CADCore"]),
        .testTarget(name: "MeshFitTests", dependencies: ["MeshFit"]),
        .testTarget(name: "ThumbnailsTests", dependencies: ["Thumbnails", "Code2CADCore"]),
        .testTarget(name: "Code2CADTests", dependencies: ["Code2CAD", "Code2CADCore", .product(name: "OCCTSwift", package: "OCCTSwift")]),
    ] + editing + platformTargets
)
