// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "camcover",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/SecondMouseAU/OCCTSwift.git", exact: "4.0.2"),
        .package(url: "https://github.com/letCAD/letCAD.git", branch: "main"),
    ],
    targets: [
        .executableTarget(name: "camcover", dependencies: [
            .product(name: "OCCTSwift", package: "OCCTSwift"),
            .product(name: "LetCAD", package: "letCAD"),
            .product(name: "LetCADParts", package: "letCAD"),
        ])
    ]
)
