import Foundation
import YumaCore

public enum InnerTubeEndpoints {
    public static let musicOrigin = "https://music.youtube.com"
    public static let youtubeOrigin = "https://www.youtube.com"
    public static let musicAPI = "https://music.youtube.com/youtubei/v1/"
    public static let swJsData = "https://music.youtube.com/sw.js_data"
}

public struct InnerTubeClientProfile: Sendable {
    public let name: String
    public let clientId: String
    public let version: String
    public let origin: String

    public init(name: String, clientId: String, version: String, origin: String) {
        self.name = name
        self.clientId = clientId
        self.version = version
        self.origin = origin
    }

    public static let webRemix = InnerTubeClientProfile(
        name: "WEB_REMIX",
        clientId: "67",
        version: "1.20261213.16.00",
        origin: InnerTubeEndpoints.musicOrigin
    )

    public static let visionOS = InnerTubeClientProfile(
        name: "VISIONOS",
        clientId: "101",
        version: "0.1",
        origin: InnerTubeEndpoints.musicOrigin
    )

    public static let iosMusic = InnerTubeClientProfile(
        name: "IOS_MUSIC",
        clientId: "26",
        version: "7.27.0",
        origin: InnerTubeEndpoints.musicOrigin
    )
}

/// Phase 2 implements full InnerTube search, browse, player, account, and library endpoints.
public protocol InnerTubeServicing: Sendable {
    func search(query: String) async throws -> [TrackSummary]
    func resolveStream(videoId: String, preferAAC: Bool) async throws -> ResolvedStream
}
