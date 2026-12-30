// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "syringe-holders",
    platforms: [.macOS(.v13)],
    dependencies: [.package(url: "https://github.com/letCAD/letCAD.git", from: "0.5.0")],
    targets: [.target(name: "syringeholders", dependencies: [.product(name: "LetCAD", package: "letCAD")])]
)
