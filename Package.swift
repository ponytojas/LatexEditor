// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LatexEditor",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "LaTeXCore", targets: ["LaTeXCore"]),
        .library(name: "LaTeXEditor", targets: ["LaTeXEditor"]),
        .executable(name: "LaTeXEditorExample", targets: ["LaTeXEditorExample"]),
    ],
    targets: [
        .target(name: "LaTeXCore"),
        .target(name: "LaTeXEditor", dependencies: ["LaTeXCore"]),
        .executableTarget(name: "LaTeXEditorExample", dependencies: ["LaTeXEditor", "LaTeXCore"]),
        .testTarget(name: "LaTeXEditorTests", dependencies: ["LaTeXEditor", "LaTeXCore"]),
        .testTarget(name: "LaTeXCoreTests", dependencies: ["LaTeXCore"]),
    ]
)
