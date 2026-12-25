import Foundation
import YumaCore

public struct SpotifyDiscoveryPlaylist: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let name: String
    public let description: String?
    public let ownerName: String?
    public let ownerId: String?
    public let artworkURL: URL?
    public let trackCount: Int

    public var isMadeForYou: Bool {
        SpotifyParsers.isMadeForYou(id: id, name: name, ownerId: ownerId, ownerName: ownerName)
    }

    public init(id: String, name: String, description: String? = nil, ownerName: String? = nil, ownerId: String? = nil, artworkURL: URL? = nil, trackCount: Int = 0) {
        self.id = id
        self.name = name
        self.description = description
        self.ownerName = ownerName
        self.ownerId = ownerId
        self.artworkURL = artworkURL
        self.trackCount = trackCount
    }
}

public struct SpotifyDiscoveryTrack: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let name: String
    public let artist: String
    public let album: String?
    public let durationSeconds: TimeInterval
    public let artworkURL: URL?
    public let isExplicit: Bool
    public let isrc: String?

    public init(
        id: String,
        name: String,
        artist: String,
        album: String? = nil,
        durationSeconds: TimeInterval = 0,
        artworkURL: URL? = nil,
        isExplicit: Bool = false,
        isrc: String? = nil
    ) {
        self.id = id
        self.name = name
        self.artist = artist
        self.album = album
        self.durationSeconds = durationSeconds
        self.artworkURL = artworkURL
        self.isExplicit = isExplicit
        self.isrc = isrc
    }

    public func asTrackSummary() -> TrackSummary {
        TrackSummary(
            id: "spotify:\(id)",
            title: name,
            artist: artist,
            album: album,
            durationSeconds: durationSeconds,
            artworkURL: artworkURL,
            isExplicit: isExplicit,
            source: .ytMusic
        )
    }
}

/// Pathfinder JSON parsers & Daily Mix / Discover Weekly classifier matching `SpotifyHomeParser.kt` & `SpotifyHomeShelfAssembler.kt`.
public enum SpotifyParsers {
    public static let madeForYouPatterns = [
        "daily mix", "discover weekly", "release radar", "daylist",
        "on repeat", "repeat rewind", "time capsule", "your top songs", "blend"
    ]

    public static func isSpotifyOwned(id: String, ownerId: String?, ownerName: String?) -> Bool {
        if id.hasPrefix("37i9dQZF1") || id.hasPrefix("37i9dQZEVX") { return true }
        if ownerId?.lowercased() == "spotify" || ownerName?.lowercased() == "spotify" { return true }
        return false
    }

    public static func isMadeForYou(id: String, name: String, ownerId: String?, ownerName: String?) -> Bool {
        let lower = name.lowercased()
        return isSpotifyOwned(id: id, ownerId: ownerId, ownerName: ownerName)
            && madeForYouPatterns.contains(where: { lower.contains($0) })
    }

    public static func parseHomePlaylists(data: Data) throws -> [(title: String, playlists: [SpotifyDiscoveryPlaylist])] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataObj = root["data"] as? [String: Any],
              let home = dataObj["home"] as? [String: Any],
              let container = home["sectionContainer"] as? [String: Any],
              let rawSections = (container["sections"] as? [String: Any])?["items"] as? [[String: Any]] else {
            return []
        }

        var result: [(String, [SpotifyDiscoveryPlaylist])] = []
        for section in rawSections {
            let secData = section["data"] as? [String: Any]
            let titleObj = secData?["title"] as? [String: Any]
            let title = (titleObj?["transformedLabel"] as? String)
                ?? (titleObj?["translatedBaseText"] as? String)
                ?? (titleObj?["text"] as? String)
                ?? "Recommended"
            let rawItems = ((section["sectionItems"] as? [String: Any])?["items"] as? [[String: Any]]) ?? []
            var playlists: [SpotifyDiscoveryPlaylist] = []
            for item in rawItems {
                guard let content = item["content"] as? [String: Any],
                      let typename = content["__typename"] as? String,
                      typename == "PlaylistResponseWrapper",
                      let wrapper = content["data"] as? [String: Any],
                      let uri = wrapper["uri"] as? String,
                      let name = wrapper["name"] as? String else {
                    continue
                }
                let id = uri.components(separatedBy: ":").last ?? uri
                let ownerData = (wrapper["ownerV2"] as? [String: Any])?["data"] as? [String: Any]
                let ownerName = ownerData?["name"] as? String
                let ownerId = (ownerData?["uri"] as? String)?.components(separatedBy: ":").last ?? (ownerData?["id"] as? String)
                let trackCount = parsePlaylistTrackCount(wrapper)
                let artwork = parseLargestImageURL(from: (((wrapper["images"] as? [String: Any])?["items"] as? [[String: Any]])?.first?["sources"] as? [[String: Any]]))
                playlists.append(
                    SpotifyDiscoveryPlaylist(
                        id: id,
                        name: name,
                        description: wrapper["description"] as? String,
                        ownerName: ownerName,
                        ownerId: ownerId,
                        artworkURL: artwork,
                        trackCount: trackCount
                    )
                )
            }
            if !playlists.isEmpty {
                result.append((title, playlists))
            }
        }
        return result
    }

    public static func parsePlaylistTracks(data: Data) throws -> [SpotifyDiscoveryTrack] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let playlistV2 = (root["data"] as? [String: Any])?["playlistV2"] as? [String: Any],
              let items = (playlistV2["content"] as? [String: Any])?["items"] as? [[String: Any]] else {
            return []
        }
        return items.compactMap { entry in
            guard let itemV2 = entry["itemV2"] as? [String: Any],
                  let track = itemV2["data"] as? [String: Any] else {
                return nil
            }
            return parseGqlTrack(track)
        }
    }

    public static func parseGqlTrack(_ track: [String: Any]) -> SpotifyDiscoveryTrack? {
        guard let uri = (track["uri"] as? String) ?? (track["_uri"] as? String),
              let name = track["name"] as? String, !name.isEmpty else {
            return nil
        }
        let id = uri.components(separatedBy: ":").last ?? uri
        let artistItems = ((track["artists"] as? [String: Any])?["items"] as? [[String: Any]]) ?? []
        let artist = artistItems.compactMap { ($0["profile"] as? [String: Any])?["name"] as? String }.joined(separator: ", ")
        let albumObj = track["albumOfTrack"] as? [String: Any]
        let albumName = albumObj?["name"] as? String
        let artwork = parseLargestImageURL(from: (albumObj?["coverArt"] as? [String: Any])?["sources"] as? [[String: Any]])
        let isrc = ((track["external_ids"] as? [String: Any])?["isrc"] as? String)
            ?? ((track["externalIds"] as? [String: Any])?["isrc"] as? String)
            ?? (track["isrc"] as? String)

        let explicitLabel = ((track["contentRating"] as? [String: Any])?["label"] as? String)
            ?? ((track["contentRating"] as? [String: Any])?["name"] as? String)
            ?? (track["contentRating"] as? String)
        let explicit = explicitLabel?.uppercased() == "EXPLICIT" || (track["explicit"] as? Bool) == true

        let durationMs = parseDurationMs(track)
        return SpotifyDiscoveryTrack(
            id: id,
            name: name,
            artist: artist,
            album: albumName,
            durationSeconds: durationMs / 1000.0,
            artworkURL: artwork,
            isExplicit: explicit,
            isrc: isrc
        )
    }

    private static func parsePlaylistTrackCount(_ obj: [String: Any]) -> Int {
        for key in ["content", "contents", "tracks", "tracksV2"] {
            if let total = (obj[key] as? [String: Any])?["totalCount"] as? Int { return total }
        }
        return (obj["totalCount"] as? Int) ?? (obj["trackCount"] as? Int) ?? (obj["numTracks"] as? Int) ?? 0
    }

    private static func parseDurationMs(_ obj: [String: Any]) -> Double {
        if let v = (obj["trackDuration"] as? [String: Any])?["totalMilliseconds"] as? NSNumber { return v.doubleValue }
        if let v = (obj["duration"] as? [String: Any])?["totalMilliseconds"] as? NSNumber { return v.doubleValue }
        if let v = obj["durationMs"] as? NSNumber { return v.doubleValue }
        if let v = obj["duration_ms"] as? NSNumber { return v.doubleValue }
        if let v = obj["duration"] as? NSNumber { return v.doubleValue * 1000.0 }
        return 0
    }

    private static func parseLargestImageURL(from sources: [[String: Any]]?) -> URL? {
        guard let sources = sources, !sources.isEmpty else { return nil }
        let sorted = sources.sorted { ($0["width"] as? Int ?? 0) > ($1["width"] as? Int ?? 0) }
        guard let urlStr = sorted.first?["url"] as? String else { return nil }
        return URL(string: urlStr)
    }
}
