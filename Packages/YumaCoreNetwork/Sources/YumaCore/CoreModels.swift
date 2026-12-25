import Foundation

public enum PlaybackSource: String, Codable, CaseIterable, Sendable {
    case ytMusic = "YT_MUSIC"
    case flac = "FLAC"
    case local = "LOCAL"
}

public enum AudioSignalBadge: String, Codable, Equatable, Sendable {
    case dolbyAtmos = "Dolby Atmos"
    case multichannelSpatial = "Spatial Audio"
    case hiResLossless = "Hi-Res Lossless"
    case lossless = "Lossless"
    case aac = "AAC"

    public var isSpatial: Bool {
        self == .dolbyAtmos || self == .multichannelSpatial
    }
}

public enum FlacQuality: String, Codable, CaseIterable, Sendable {
    case cd = "CD"
    case hiRes = "HI_RES"
    case max = "MAX"
}

public struct TrackSummary: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let title: String
    public let artist: String
    public let album: String?
    public let durationSeconds: TimeInterval
    public let artworkURL: URL?
    public let isExplicit: Bool
    public let source: PlaybackSource

    public init(
        id: String,
        title: String,
        artist: String,
        album: String? = nil,
        durationSeconds: TimeInterval = 0,
        artworkURL: URL? = nil,
        isExplicit: Bool = false,
        source: PlaybackSource = .ytMusic
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.durationSeconds = durationSeconds
        self.artworkURL = artworkURL
        self.isExplicit = isExplicit
        self.source = source
    }
}

public struct ResolvedStream: Codable, Equatable, Sendable {
    public let url: URL
    public let source: PlaybackSource
    public let mimeType: String
    public let bitrate: Int
    public let sampleRate: Int?
    public let bitsPerSample: Int?
    public let perceptualLoudnessDb: Double?
    public let expiresAt: Date?
    public let origin: String
    public let headers: [String: String]

    public init(
        url: URL,
        source: PlaybackSource,
        mimeType: String,
        bitrate: Int,
        sampleRate: Int? = nil,
        bitsPerSample: Int? = nil,
        perceptualLoudnessDb: Double? = nil,
        expiresAt: Date? = nil,
        origin: String,
        headers: [String: String] = [:]
    ) {
        self.url = url
        self.source = source
        self.mimeType = mimeType
        self.bitrate = bitrate
        self.sampleRate = sampleRate
        self.bitsPerSample = bitsPerSample
        self.perceptualLoudnessDb = perceptualLoudnessDb
        self.expiresAt = expiresAt
        self.origin = origin
        self.headers = headers
    }
}

public enum YumaMath {
    public static func lerp(_ start: Double, _ end: Double, t: Double) -> Double {
        start + (end - start) * t
    }

    public static func lerp3(_ a: Double, _ b: Double, _ c: Double, t: Double) -> Double {
        if t < 0.5 {
            return lerp(a, b, t: t * 2.0)
        }
        return lerp(b, c, t: (t - 0.5) * 2.0)
    }

    public static func levenshteinDistance(_ lhs: String, _ rhs: String) -> Int {
        let a = Array(lhs)
        let b = Array(rhs)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }

        var previous = Array(0...b.count)
        var current = Array(repeating: 0, count: b.count + 1)

        for i in 1...a.count {
            current[0] = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                current[j] = min(
                    previous[j] + 1,
                    current[j - 1] + 1,
                    previous[j - 1] + cost
                )
            }
            swap(&previous, &current)
        }
        return previous[b.count]
    }
}

/// Source-scoped disk cache key helpers mirroring Android's `MusicServiceCacheSpec`.
public enum StreamCacheKey {
    public static let ytPrefix = "stream_v2_YT_MUSIC_"
    public static let flacPrefix = "stream_v2_FLAC_"

    public static func make(mediaId: String, source: PlaybackSource) -> String {
        switch source {
        case .ytMusic: return "\(ytPrefix)\(mediaId)"
        case .flac: return "\(flacPrefix)\(mediaId)"
        case .local: return "local_\(mediaId)"
        }
    }

    public static func formatRecordId(mediaId: String, source: PlaybackSource) -> String {
        "\(mediaId)_\(source.rawValue)"
    }
}
