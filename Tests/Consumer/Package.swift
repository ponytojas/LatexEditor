// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LatexEditorConsumer",
    platforms: [.macOS(.v13)],
    dependencies: [.package(name: "LatexEditor", path: "../..")],
    targets: [
        .executableTarget(
            name: "Consumer",
            dependencies: [.product(name: "LaTeXCore", package: "LatexEditor")]
        ),
    ]
)
