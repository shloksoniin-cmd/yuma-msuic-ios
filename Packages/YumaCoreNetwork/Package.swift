// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "YumaCoreNetwork",
    platforms: [
        .iOS(.v17)
    ],
    products: [
        .library(name: "YumaCore", targets: ["YumaCore"]),
        .library(name: "YumaTransport", targets: ["YumaTransport"]),
        .library(name: "YumaCipher", targets: ["YumaCipher"]),
        .library(name: "InnerTube", targets: ["InnerTube"]),
        .library(name: "SpotifyCore", targets: ["SpotifyCore"]),
        .library(name: "FlacCore", targets: ["FlacCore"]),
        .library(name: "YumaLyrics", targets: ["YumaLyrics"]),
        .library(name: "YumaCanvas", targets: ["YumaCanvas"])
    ],
    targets: [
        .target(
            name: "YumaCore",
            dependencies: []
        ),
        .target(
            name: "YumaTransport",
            dependencies: ["YumaCore"]
        ),
        .target(
            name: "YumaCipher",
            dependencies: ["YumaCore", "YumaTransport"]
        ),
        .target(
            name: "InnerTube",
            dependencies: ["YumaCore", "YumaTransport", "YumaCipher"]
        ),
        .target(
            name: "SpotifyCore",
            dependencies: ["YumaCore", "YumaTransport", "InnerTube"]
        ),
        .target(
            name: "FlacCore",
            dependencies: ["YumaCore", "YumaTransport", "InnerTube"]
        ),
        .target(
            name: "YumaLyrics",
            dependencies: ["YumaCore", "YumaTransport"]
        ),
        .target(
            name: "YumaCanvas",
            dependencies: ["YumaCore", "YumaTransport"]
        )
    ],
    swiftLanguageVersions: [.v5]
)
