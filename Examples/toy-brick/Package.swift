// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "toy-brick",
    platforms: [.macOS(.v13)],
    dependencies: [.package(url: "https://github.com/letCAD/letCAD.git", branch: "main")],
    targets: [.target(name: "toybrick", dependencies: [.product(name: "LetCAD", package: "letCAD"), .product(name: "Parts", package: "letCAD")])]
)
