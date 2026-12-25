// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "YumaDesignSystem",
    platforms: [
        .iOS(.v17)
    ],
    products: [
        .library(name: "YDS", targets: ["YDS"]),
        .library(name: "YumaShaders", targets: ["YumaShaders"]),
        .library(name: "YumaComponents", targets: ["YumaComponents"])
    ],
    dependencies: [
        .package(path: "../YumaCoreNetwork"),
        .package(path: "../YumaCoreData")
    ],
    targets: [
        .target(
            name: "YDS",
            dependencies: []
        ),
        .target(
            name: "YumaShaders",
            dependencies: [],
            resources: [
                .process("Shaders/YumaShaders.metal")
            ]
        ),
        .target(
            name: "YumaComponents",
            dependencies: [
                "YDS",
                "YumaShaders",
                .product(name: "YumaCore", package: "YumaCoreNetwork"),
                .product(name: "YumaLyrics", package: "YumaCoreNetwork"),
                .product(name: "YumaPreferences", package: "YumaCoreData")
            ]
        )
    ],
    swiftLanguageVersions: [.v5]
)
