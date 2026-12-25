import Foundation
import InnerTube
import YumaCore
import YumaTransport

/// Fetches Spotify discovery feeds (Daily Mixes, Discover Weekly, playlists) via Pathfinder GraphQL
/// and maps Spotify tracks into playable InnerTube `TrackSummary` models using `TrackMatcher`.
public final class SpotifyDiscoveryService: SpotifyDiscoveryServicing, @unchecked Sendable {
    private let http: HTTPPerforming
    private let authManager: SpotifyAuthManager
    private let webClientToken: SpotifyWebClientTokenResolver
    private let innerTube: InnerTubeServicing

    public init(
        http: HTTPPerforming = URLSessionHTTPClient(),
        authManager: SpotifyAuthManager? = nil,
        webClientToken: SpotifyWebClientTokenResolver? = nil,
        innerTube: InnerTubeServicing
    ) {
        self.http = http
        self.authManager = authManager ?? SpotifyAuthManager(http: http)
        self.webClientToken = webClientToken ?? SpotifyWebClientTokenResolver(http: http)
        self.innerTube = innerTube
    }

    public func fetchHomeSuggestions() async throws -> [SpotifyDiscoverySection] {
        let variables: [String: Any] = [
            "timeZone": TimeZone.current.identifier,
            "sp_t": "",
            "facet": "",
            "sectionItemsLimit": 10
        ]
        let data = try await executePathfinder(operation: .home, variables: variables)
        let rawSections = try SpotifyParsers.parseHomePlaylists(data: data)

        var output: [SpotifyDiscoverySection] = []
        for (idx, section) in rawSections.enumerated() {
            let mapped = section.playlists.map { playlist in
                TrackSummary(
                    id: "spotify:playlist:\(playlist.id)",
                    title: playlist.name,
                    artist: playlist.ownerName ?? "Spotify",
                    album: playlist.isMadeForYou ? "Made For You" : nil,
                    durationSeconds: 0,
                    artworkURL: playlist.artworkURL,
                    isExplicit: false,
                    source: .ytMusic
                )
            }
            output.append(SpotifyDiscoverySection(id: "sp_home_\(idx)", title: section.title, items: mapped))
        }
        return output
    }

    public func fetchPlaylistTracks(playlistId: String, offset: Int = 0, limit: Int = 50) async throws -> [SpotifyDiscoveryTrack] {
        let variables: [String: Any] = [
            "uri": "spotify:playlist:\(playlistId)",
            "offset": offset,
            "limit": limit,
            "enableWatchFeedEntrypoint": false
        ]
        let data = try await executePathfinder(operation: .fetchPlaylist, variables: variables)
        return try SpotifyParsers.parsePlaylistTracks(data: data)
    }

    /// Maps a Spotify discovery track into a playable InnerTube `TrackSummary` via `TrackMatcher`.
    public func resolvePlayableTrack(for track: SpotifyDiscoveryTrack) async throws -> TrackSummary? {
        let queryString = "\(track.artist) \(track.name)".trimmingCharacters(in: .whitespaces)
        let results = try await innerTube.search(query: queryString)
        let candidates = results.map {
            TrackCandidate(
                id: $0.id,
                title: $0.title,
                artist: $0.artist,
                album: $0.album,
                durationSeconds: $0.durationSeconds,
                isrc: nil
            )
        }
        let target = TrackQuery(
            title: track.name,
            artist: track.artist,
            album: track.album,
            durationSeconds: track.durationSeconds > 0 ? track.durationSeconds : nil,
            isrc: track.isrc
        )
        guard let matched = TrackMatcher.bestMatch(query: target, candidates: candidates) else {
            return nil
        }
        return results.first(where: { $0.id == matched.id })
    }

    private func executePathfinder(operation: SpotifyPersistedOperation, variables: [String: Any]) async throws -> Data {
        guard let url = URL(string: SpotifyEndpoints.pathfinderGraphQL) else {
            throw HTTPClientError.invalidURL(SpotifyEndpoints.pathfinderGraphQL)
        }
        let bundle = try await authManager.ensureAccessToken()
        let clientToken = try await webClientToken.resolve()
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = try SpotifyGqlPayloadBuilder.buildJSON(operation: operation, variables: variables)
        request.setValue("application/json;charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("WebPlayer", forHTTPHeaderField: "app-platform")
        request.setValue(SpotifyWebClientTokenResolver.webClientVersion, forHTTPHeaderField: "spotify-app-version")
        request.setValue(SpotifyWebClientTokenResolver.webOrigin, forHTTPHeaderField: "Origin")
        request.setValue("\(SpotifyWebClientTokenResolver.webOrigin)/", forHTTPHeaderField: "Referer")
        request.setValue(SpotifyWebClientTokenResolver.webUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("Bearer \(bundle.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(clientToken, forHTTPHeaderField: "client-token")

        let (data, response) = try await http.data(for: request)
        if response.statusCode == 401 || response.statusCode == 403 {
            await webClientToken.invalidate()
        }
        guard (200..<300).contains(response.statusCode) else {
            throw HTTPClientError.httpStatus(code: response.statusCode, body: "Pathfinder \(operation.rawValue)", retryAfterSeconds: response.retryAfterSeconds)
        }
        return data
    }
}
