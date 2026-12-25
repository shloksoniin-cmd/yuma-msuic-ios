// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "YumaFeatures",
    platforms: [
        .iOS(.v17)
    ],
    products: [
        .library(name: "YumaFeatures", targets: ["YumaFeatures"])
    ],
    dependencies: [
        .package(path: "../YumaCoreNetwork"),
        .package(path: "../YumaCoreData"),
        .package(path: "../YumaCoreAudio"),
        .package(path: "../YumaDesignSystem")
    ],
    targets: [
        .target(
            name: "YumaFeatures",
            dependencies: [
                .product(name: "YumaCore", package: "YumaCoreNetwork"),
                .product(name: "YumaTransport", package: "YumaCoreNetwork"),
                .product(name: "YumaCipher", package: "YumaCoreNetwork"),
                .product(name: "InnerTube", package: "YumaCoreNetwork"),
                .product(name: "SpotifyCore", package: "YumaCoreNetwork"),
                .product(name: "FlacCore", package: "YumaCoreNetwork"),
                .product(name: "YumaLyrics", package: "YumaCoreNetwork"),
                .product(name: "YumaPersistence", package: "YumaCoreData"),
                .product(name: "YumaPreferences", package: "YumaCoreData"),
                .product(name: "YumaKeychain", package: "YumaCoreData"),
                .product(name: "YumaAudioDSP", package: "YumaCoreAudio"),
                .product(name: "YumaAudioEngine", package: "YumaCoreAudio"),
                .product(name: "YumaSession", package: "YumaCoreAudio"),
                .product(name: "YDS", package: "YumaDesignSystem"),
                .product(name: "YumaShaders", package: "YumaDesignSystem"),
                .product(name: "YumaComponents", package: "YumaDesignSystem")
            ]
        )
    ],
    swiftLanguageVersions: [.v5]
)
