// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "phone-stand",
    platforms: [.macOS(.v13)],
    dependencies: [.package(url: "https://github.com/letCAD/letCAD.git", from: "0.3.0")],
    targets: [.target(name: "phonestand", dependencies: [.product(name: "LetCAD", package: "letCAD")])]
)
