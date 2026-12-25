import Foundation
import YumaTransport

/// All 15 persisted GraphQL query hashes verbatim from `SpotifyHashProvider.kt`.
public enum SpotifyPersistedOperation: String, CaseIterable, Sendable {
    case profileAttributes
    case libraryV3
    case fetchPlaylist
    case fetchLibraryTracks
    case searchDesktop
    case queryArtistOverview
    case getAlbum
    case queryWhatsNewFeed
    case addToPlaylist
    case removeFromPlaylist
    case moveItemsInPlaylist
    case editPlaylistAttributes
    case addToLibrary
    case removeFromLibrary
    case home

    public var sha256Hash: String {
        switch self {
        case .profileAttributes: return "53bcb064f6cd18c23f752bc324a791194d20df612d8e1239c735144ab0399ced"
        case .libraryV3: return "973e511ca44261fda7eebac8b653155e7caee3675abb4fb110cc1b8c78b091c3"
        case .fetchPlaylist: return "346811f856fb0b7e4f6c59f8ebea78dd081c6e2fb01b77c954b26259d5fc6763"
        case .fetchLibraryTracks: return "087278b20b743578a6262c2b0b4bcd20d879c503cc359a2285baf083ef944240"
        case .searchDesktop: return "4801118d4a100f756e833d33984436a3899cff359c532f8fd3aaf174b60b3b49"
        case .queryArtistOverview: return "5b9e64f43843fa3a9b6a98543600299b0a2cbbbccfdcdcef2402eb9c1017ca4c"
        case .getAlbum: return "b9bfabef66ed756e5e13f68a942deb60bd4125ec1f1be8cc42769dc0259b4b10"
        case .queryWhatsNewFeed: return "3b53dede3c6054e8b7c962dd280eb6761c5d1c82b06b039f4110d76a62b4966b"
        case .addToPlaylist: return "47b2a1234b17748d332dd0431534f22450e9ecbb3d5ddcdacbd83368636a0990"
        case .removeFromPlaylist: return "47b2a1234b17748d332dd0431534f22450e9ecbb3d5ddcdacbd83368636a0990"
        case .moveItemsInPlaylist: return "47b2a1234b17748d332dd0431534f22450e9ecbb3d5ddcdacbd83368636a0990"
        case .editPlaylistAttributes: return "35a1a9ce3a2f4f8c32ee0e24c63c2069c6613c0a0b7e56d0e40dabe69a0b4f80"
        case .addToLibrary: return "7c5a69420e2bfae3da5cc4e14cbc8bb3f6090f80afc00ffc179177f19be3f33d"
        case .removeFromLibrary: return "7c5a69420e2bfae3da5cc4e14cbc8bb3f6090f80afc00ffc179177f19be3f33d"
        case .home: return "e8cedfc1aa7cc8bad7a83a3f39456164fbca7eb92dd626640a5910991ec898c0"
        }
    }
}

public enum SpotifyGqlPayloadBuilder {
    public static func buildJSON(
        operation: SpotifyPersistedOperation,
        variables: [String: Any],
        overrideHash: String? = nil
    ) throws -> Data {
        let payload: [String: Any] = [
            "variables": variables,
            "operationName": operation.rawValue,
            "extensions": [
                "persistedQuery": [
                    "version": 1,
                    "sha256Hash": overrideHash ?? operation.sha256Hash
                ]
            ]
        ]
        return try JSONSerialization.data(withJSONObject: payload)
    }
}

/// Resolves JSON web `client-token` used by Spotify Pathfinder GraphQL requests.
public actor SpotifyWebClientTokenResolver {
    public static let webClientID = "d8a5ed958d274c2e8ee717e6a4b0971d"
    public static let webClientVersion = "1.3.14.779.g4bab4af7ca2a"
    public static let webOrigin = "https://open.spotify.com"
    public static let webUserAgent = "Mozilla/5.0 (X11; Linux x86_64; rv:161.0) Gecko/20100101 Firefox/161.0"

    private let http: HTTPPerforming
    private let deviceId: String
    private var cachedToken: String?
    private var expiresAt: Date = .distantPast

    public init(http: HTTPPerforming = URLSessionHTTPClient(), deviceId: String = UUID().uuidString) {
        self.http = http
        self.deviceId = deviceId
    }

    public func invalidate() {
        cachedToken = nil
        expiresAt = .distantPast
    }

    public func resolve(now: Date = Date()) async throws -> String {
        if let token = cachedToken, now < expiresAt {
            return token
        }
        guard let url = URL(string: SpotifyEndpoints.clientToken) else {
            throw HTTPClientError.invalidURL(SpotifyEndpoints.clientToken)
        }
        let body: [String: Any] = [
            "client_data": [
                "client_version": Self.webClientVersion,
                "client_id": Self.webClientID,
                "js_sdk_data": [
                    "device_brand": "unknown",
                    "device_model": "unknown",
                    "os": "windows",
                    "os_version": "NT 10.0",
                    "device_id": deviceId,
                    "device_type": "computer"
                ]
            ]
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(Self.webUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(Self.webOrigin, forHTTPHeaderField: "Origin")
        request.setValue("\(Self.webOrigin)/", forHTTPHeaderField: "Referer")

        let (data, response) = try await http.data(for: request)
        guard (200..<300).contains(response.statusCode),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let granted = json["granted_token"] as? [String: Any],
              let token = granted["token"] as? String, !token.isEmpty else {
            throw HTTPClientError.httpStatus(code: response.statusCode, body: "Failed web clienttoken", retryAfterSeconds: response.retryAfterSeconds)
        }
        let expiresSec = granted["expires_after_seconds"] as? Int ?? 3600
        let refreshSec = granted["refresh_after_seconds"] as? Int ?? expiresSec
        let effective = min(expiresSec, refreshSec > 0 ? refreshSec : expiresSec)
        let skew = min(30.0, Double(effective) * 0.1)
        cachedToken = token
        expiresAt = now.addingTimeInterval(max(10, Double(effective) - skew))
        return token
    }
}
