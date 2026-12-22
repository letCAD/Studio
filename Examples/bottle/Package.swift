// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "bottle",
    platforms: [.macOS(.v13)],
    dependencies: [.package(url: "https://github.com/letCAD/letCAD.git", branch: "main")],
    targets: [.target(name: "bottle", dependencies: [.product(name: "LetCAD", package: "letCAD")])]
)
