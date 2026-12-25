import Foundation
import YumaCore

public enum InnerTubeEndpoints {
    public static let musicOrigin = "https://music.youtube.com"
    public static let musicReferer = "https://music.youtube.com/"
    public static let youtubeOrigin = "https://www.youtube.com"
    public static let youtubeReferer = "https://www.youtube.com/"
    public static let youtubeTVReferer = "https://www.youtube.com/tv"
    public static let musicAPI = "https://music.youtube.com/youtubei/v1/"
    public static let swJsData = "https://music.youtube.com/sw.js_data"
    public static let homeBrowseId = "FEmusic_home"
}

public enum InnerTubeSearchFilter: String, CaseIterable, Sendable {
    case songs = "EgWKAQIIAWoQEAMQBBAJEAoQBRAREBAQFQ%3D%3D"
    case videos = "EgWKAQIQAWoKEAkQChAFEAMQBA%3D%3D"
    case albums = "EgWKAQIYAWoKEAkQChAFEAMQBA%3D%3D"
    case artists = "EgWKAQIgAWoKEAkQChAFEAMQBA%3D%3D"
    case featuredPlaylists = "EgeKAQQoADgBagwQDhAKEAMQBRAJEAQ%3D"
    case communityPlaylists = "EgeKAQQoAEABagoQAxAEEAoQCRAF"
}

public struct InnerTubeClientProfile: Equatable, Sendable {
    public let name: String
    public let clientId: String
    public let version: String
    public let userAgent: String
    public let osName: String?
    public let osVersion: String?
    public let deviceMake: String?
    public let deviceModel: String?
    public let androidSdkVersion: String?
    public let loginSupported: Bool
    public let loginRequired: Bool
    public let useSignatureTimestamp: Bool
    public let useWebPoTokens: Bool
    public let isEmbedded: Bool

    public var isTVClient: Bool {
        name == "TVHTML5" || name == "TVHTML5_SIMPLY_EMBEDDED_PLAYER" || name == "TVHTML5_SIMPLY"
    }

    public var isWebLikeClient: Bool {
        name == "WEB" || name == "WEB_REMIX" || name == "WEB_CREATOR" || name == "MWEB" || name == "WEB_EMBEDDED_PLAYER"
    }

    public var requestOrigin: String {
        switch name {
        case "WEB", "TVHTML5", "TVHTML5_SIMPLY_EMBEDDED_PLAYER", "TVHTML5_SIMPLY":
            return InnerTubeEndpoints.youtubeOrigin
        default:
            return InnerTubeEndpoints.musicOrigin
        }
    }

    public var requestReferer: String {
        switch name {
        case "WEB": return InnerTubeEndpoints.youtubeReferer
        case "TVHTML5", "TVHTML5_SIMPLY_EMBEDDED_PLAYER", "TVHTML5_SIMPLY": return InnerTubeEndpoints.youtubeTVReferer
        default: return InnerTubeEndpoints.musicReferer
        }
    }

    /// Headers required when downloading from `googlevideo.com`, matching Android's `StreamClientUtils.kt`.
    /// Native clients (`IOS`, `ANDROID_VR`, `VISIONOS`) must NOT send `Origin` or `Referer`.
    public func streamDownloadHeaders(cookie: String? = nil) -> [String: String] {
        var headers: [String: String] = ["User-Agent": userAgent]
        if isTVClient {
            headers["Origin"] = InnerTubeEndpoints.youtubeOrigin
            headers["Referer"] = InnerTubeEndpoints.youtubeTVReferer
        } else if isWebLikeClient {
            headers["Origin"] = InnerTubeEndpoints.musicOrigin
            headers["Referer"] = InnerTubeEndpoints.musicReferer
        }
        if (isTVClient || isWebLikeClient), let cookie = cookie, !cookie.isEmpty {
            headers["Cookie"] = cookie
        }
        return headers
    }

    public func apiURL(endpoint: String) -> String {
        "\(requestOrigin)/youtubei/v1/\(endpoint)"
    }

    public init(
        name: String,
        clientId: String,
        version: String,
        userAgent: String,
        osName: String? = nil,
        osVersion: String? = nil,
        deviceMake: String? = nil,
        deviceModel: String? = nil,
        androidSdkVersion: String? = nil,
        loginSupported: Bool = false,
        loginRequired: Bool = false,
        useSignatureTimestamp: Bool = false,
        useWebPoTokens: Bool = false,
        isEmbedded: Bool = false
    ) {
        self.name = name
        self.clientId = clientId
        self.version = version
        self.userAgent = userAgent
        self.osName = osName
        self.osVersion = osVersion
        self.deviceMake = deviceMake
        self.deviceModel = deviceModel
        self.androidSdkVersion = androidSdkVersion
        self.loginSupported = loginSupported
        self.loginRequired = loginRequired
        self.useSignatureTimestamp = useSignatureTimestamp
        self.useWebPoTokens = useWebPoTokens
        self.isEmbedded = isEmbedded
    }

    public static let webRemix = InnerTubeClientProfile(
        name: "WEB_REMIX",
        clientId: "67",
        version: "1.20261213.16.00",
        userAgent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0",
        loginSupported: true,
        useSignatureTimestamp: true,
        useWebPoTokens: true
    )

    public static let visionOS = InnerTubeClientProfile(
        name: "VISIONOS",
        clientId: "101",
        version: "0.1",
        userAgent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
        osName: "visionOS",
        osVersion: "1.3.21O771",
        deviceMake: "Apple",
        deviceModel: "RealityDevice14,1"
    )

    public static let iosMusic = InnerTubeClientProfile(
        name: "IOS_MUSIC",
        clientId: "26",
        version: "7.27.0",
        userAgent: "com.google.ios.youtubemusic/7.27.0 (iPhone16,2; U; CPU iOS 17_5_1 like Mac OS X;)",
        osName: "iOS",
        osVersion: "17.5.1.21F90",
        deviceMake: "Apple",
        deviceModel: "iPhone16,2"
    )

    public static let ios = InnerTubeClientProfile(
        name: "IOS",
        clientId: "5",
        version: "19.29.1",
        userAgent: "com.google.ios.youtube/19.29.1 (iPhone16,2; U; CPU iOS 17_5_1 like Mac OS X;)",
        osVersion: "17.5.1.21F90"
    )

    public static let androidVRNoAuth = InnerTubeClientProfile(
        name: "ANDROID_VR",
        clientId: "28",
        version: "1.37",
        userAgent: "com.google.android.apps.youtube.vr.oculus/1.37 (Linux; U; Android 12; en_US; Quest 3; Build/SQ3A.220605.009.A1; Cronet/107.0.5284.2)",
        osName: "Android",
        osVersion: "12",
        deviceMake: "Oculus",
        deviceModel: "Quest 3",
        androidSdkVersion: "32"
    )

    public static let androidVR16148 = InnerTubeClientProfile(
        name: "ANDROID_VR",
        clientId: "28",
        version: "1.61.48",
        userAgent: "com.google.android.apps.youtube.vr.oculus/1.61.48 (Linux; U; Android 12; en_US; Quest 3; Build/SQ3A.220605.009.A1; Cronet/132.0.6808.3)",
        osName: "Android",
        osVersion: "12",
        deviceMake: "Oculus",
        deviceModel: "Quest 3",
        androidSdkVersion: "32"
    )

    public static let tvHtml5 = InnerTubeClientProfile(
        name: "TVHTML5",
        clientId: "7",
        version: "7.20260114.00.00",
        userAgent: "Mozilla/5.0 (Cobalt/25.lts.2; Linux) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36",
        loginSupported: true,
        loginRequired: true,
        useSignatureTimestamp: true
    )

    public static let tvHtml5SimplyEmbedded = InnerTubeClientProfile(
        name: "TVHTML5_SIMPLY_EMBEDDED_PLAYER",
        clientId: "85",
        version: "2.0",
        userAgent: "Mozilla/5.0 (PlayStation; PlayStation 4/12.02) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.4 Safari/605.1.15",
        loginSupported: true,
        loginRequired: true,
        useSignatureTimestamp: true,
        isEmbedded: true
    )

    /// Fallback ladder matching Android `PlaybackClientSelector.STREAM_FALLBACK_CLIENTS`,
    /// prioritizing clients that do not require a Web PoToken first.
    public static let streamFallbackLadder: [InnerTubeClientProfile] = [
        .ios,
        .androidVRNoAuth,
        .androidVR16148,
        .iosMusic,
        .visionOS,
        .tvHtml5,
        .tvHtml5SimplyEmbedded,
        .webRemix
    ]
}

public protocol InnerTubeServicing: Sendable {
    func search(query: String) async throws -> [TrackSummary]
    func resolveStream(videoId: String, preferAAC: Bool) async throws -> ResolvedStream
}
