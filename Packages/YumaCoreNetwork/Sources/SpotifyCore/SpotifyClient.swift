import Foundation
import YumaCore

public enum SpotifyEndpoints {
    public static let clientToken = "https://clienttoken.spotify.com/v1/clienttoken"
    public static let login5V4 = "https://login5.spotify.com/v4/login"
    public static let login5V3 = "https://login5.spotify.com/v3/login"
    public static let pathfinderGraphQL = "https://api-partner.spotify.com/pathfinder/v2/query"
    public static let spclientBase = "https://spclient.wg.spotify.com/"
    public static let webAPI = "https://api.spotify.com/v1/"
    public static let anonymousToken = "https://open.spotify.com/api/token"
    public static let serverTime = "https://open.spotify.com/api/server-time"
}

public enum SpotifyAuthMethod: String, Codable, Sendable {
    case emailOTP
    case googleOAuth
    case anonymousTOTP
}

public struct SpotifyDiscoverySection: Identifiable, Codable, Sendable {
    public let id: String
    public let title: String
    public let items: [TrackSummary]

    public init(id: String, title: String, items: [TrackSummary]) {
        self.id = id
        self.title = title
        self.items = items
    }
}

/// Phase 2 implements Login5 protobuf auth (Email OTP + Google OAuth WKWebView),
/// anonymous TOTP fallback, Pathfinder GraphQL, and `spclient` discovery suggestions.
public protocol SpotifyDiscoveryServicing: Sendable {
    func fetchHomeSuggestions() async throws -> [SpotifyDiscoverySection]
}
