// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "YumaCoreAudio",
    platforms: [
        .iOS(.v17)
    ],
    products: [
        .library(name: "YumaAudioDSP", targets: ["YumaAudioDSP"]),
        .library(name: "YumaSession", targets: ["YumaSession"]),
        .library(name: "YumaAudioEngine", targets: ["YumaAudioEngine"]),
        .library(name: "YumaVideo", targets: ["YumaVideo"])
    ],
    dependencies: [
        .package(path: "../YumaCoreNetwork")
    ],
    targets: [
        .target(
            name: "YumaAudioDSP",
            dependencies: [
                .product(name: "YumaCore", package: "YumaCoreNetwork")
            ]
        ),
        .target(
            name: "YumaSession",
            dependencies: [
                .product(name: "YumaCore", package: "YumaCoreNetwork")
            ]
        ),
        .target(
            name: "YumaAudioEngine",
            dependencies: [
                .product(name: "YumaCore", package: "YumaCoreNetwork"),
                .product(name: "YumaTransport", package: "YumaCoreNetwork"),
                .product(name: "FlacCore", package: "YumaCoreNetwork"),
                "YumaAudioDSP",
                "YumaSession"
            ]
        ),
        .target(
            name: "YumaVideo",
            dependencies: [
                .product(name: "YumaCore", package: "YumaCoreNetwork")
            ]
        )
    ],
    swiftLanguageVersions: [.v5]
)
