// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "box",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/SecondMouseAU/OCCTSwift.git", exact: "4.0.2")
    ],
    targets: [
        .executableTarget(name: "box", dependencies: [.product(name: "OCCTSwift", package: "OCCTSwift")])
    ]
)
