// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "drone-frame",
    platforms: [.macOS(.v13)],
    dependencies: [.package(url: "https://github.com/letCAD/letCAD.git", from: "0.3.0")],
    targets: [.target(name: "droneframe", dependencies: [.product(name: "LetCAD", package: "letCAD"), .product(name: "Parts", package: "letCAD")])]
)
