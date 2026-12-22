// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "wrench",
    platforms: [.macOS(.v13)],
    dependencies: [.package(url: "https://github.com/letCAD/letCAD.git", branch: "main")],
    targets: [.target(name: "wrench", dependencies: [.product(name: "LetCAD", package: "letCAD")])]
)
