// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "parts-library",
    platforms: [.macOS(.v13)],
    dependencies: [.package(url: "https://github.com/letCAD/letCAD.git", from: "0.2.0")],
    targets: [.target(name: "partslibrary", dependencies: [.product(name: "LetCAD", package: "letCAD"), .product(name: "Parts", package: "letCAD")])]
)
