// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EditorBenchmarks",
    platforms: [.macOS(.v13)],
    dependencies: [.package(name: "LatexEditor", path: "..")],
    targets: [
        .executableTarget(
            name: "VisibleEditorBenchmark",
            dependencies: [
                .product(name: "LaTeXCore", package: "LatexEditor"),
                .product(name: "LaTeXEditor", package: "LatexEditor"),
            ]
        ),
        .executableTarget(
            name: "EditorBenchmark",
            dependencies: [
                .product(name: "LaTeXCore", package: "LatexEditor"),
                .product(name: "LaTeXEditor", package: "LatexEditor"),
            ]
        ),
    ]
)
