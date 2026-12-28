// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "coin-case",
    platforms: [.macOS(.v13)],
    dependencies: [.package(url: "https://github.com/letCAD/letCAD.git", from: "0.2.0")],
    targets: [.target(name: "coincase", dependencies: [.product(name: "LetCAD", package: "letCAD")])]
)
