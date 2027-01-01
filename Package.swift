// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "JBCore",
    platforms: [
        .iOS(.v16),
        .macOS(.v13) // allows `swift test` to run in CI / on a Mac during development
    ],
    products: [
        .library(name: "JBCore", targets: ["JBCore"])
    ],
    targets: [
        .systemLibrary(
            name: "CKaiCrypto",
            pkgConfig: "libcrypto",
            providers: [.apt(["libssl-dev"])]
        ),
        .target(
            name: "CKaiZIP",
            linkerSettings: [.linkedLibrary("z")]
        ),
        .target(
            name: "JBCore",
            dependencies: [
                "CKaiZIP",
                .target(name: "CKaiCrypto", condition: .when(platforms: [.linux]))
            ],
            path: "Sources/JBCore"
        ),
        .testTarget(
            name: "JBCoreTests",
            dependencies: ["JBCore"],
            path: "Tests/JBCoreTests",
            resources: [.process("Fixtures")]
        )
    ]
)
