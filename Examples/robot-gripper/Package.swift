// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "robot-gripper",
    platforms: [.macOS(.v13)],
    dependencies: [.package(url: "https://github.com/letCAD/letCAD.git", branch: "main")],
    targets: [.target(name: "robotgripper", dependencies: [.product(name: "LetCAD", package: "letCAD"), .product(name: "Parts", package: "letCAD")])]
)
