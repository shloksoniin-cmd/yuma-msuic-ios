// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "YumaCoreData",
    platforms: [
        .iOS(.v17)
    ],
    products: [
        .library(name: "YumaPersistence", targets: ["YumaPersistence"]),
        .library(name: "YumaPreferences", targets: ["YumaPreferences"]),
        .library(name: "YumaKeychain", targets: ["YumaKeychain"]),
        .library(name: "YumaBackup", targets: ["YumaBackup"])
    ],
    dependencies: [
        .package(path: "../YumaCoreNetwork")
    ],
    targets: [
        .target(
            name: "YumaPersistence",
            dependencies: [
                .product(name: "YumaCore", package: "YumaCoreNetwork")
            ]
        ),
        .target(
            name: "YumaPreferences",
            dependencies: [
                .product(name: "YumaCore", package: "YumaCoreNetwork")
            ]
        ),
        .target(
            name: "YumaKeychain",
            dependencies: [
                .product(name: "YumaCore", package: "YumaCoreNetwork"),
                .product(name: "InnerTube", package: "YumaCoreNetwork"),
                .product(name: "SpotifyCore", package: "YumaCoreNetwork"),
                .product(name: "FlacCore", package: "YumaCoreNetwork")
            ]
        ),
        .target(
            name: "YumaBackup",
            dependencies: ["YumaPersistence", "YumaPreferences", "YumaKeychain"]
        )
    ],
    swiftLanguageVersions: [.v5]
)
