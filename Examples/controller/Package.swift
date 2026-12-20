// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "controller",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/SecondMouseAU/OCCTSwift.git", exact: "4.0.2"),
        // for the Shapes and Parts libraries; a project of your own points at the code2CAD repository instead
        .package(name: "code2CAD", path: "../.."),
    ],
    targets: [
        .executableTarget(name: "controller", dependencies: [
            .product(name: "OCCTSwift", package: "OCCTSwift"),
            .product(name: "Shapes", package: "code2CAD"),
            .product(name: "Parts", package: "code2CAD"),
        ])
    ]
)
