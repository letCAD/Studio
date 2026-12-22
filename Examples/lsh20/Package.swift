// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "lsh20",
    platforms: [.macOS(.v13)],
    dependencies: [.package(url: "https://github.com/letCAD/letCAD.git", branch: "main")],
    targets: [.target(name: "lsh20", dependencies: [.product(name: "LetCAD", package: "letCAD")])]
)
