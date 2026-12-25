import Foundation

public struct TrackQuery: Equatable, Sendable {
    public let title: String
    public let artist: String
    public let album: String?
    public let durationSeconds: TimeInterval?
    public let isrc: String?

    public init(
        title: String,
        artist: String,
        album: String? = nil,
        durationSeconds: TimeInterval? = nil,
        isrc: String? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.durationSeconds = durationSeconds
        self.isrc = isrc
    }
}

public struct TrackCandidate: Equatable, Sendable {
    public let id: String
    public let title: String
    public let artist: String
    public let album: String?
    public let durationSeconds: TimeInterval
    public let isrc: String?

    public init(
        id: String,
        title: String,
        artist: String,
        album: String? = nil,
        durationSeconds: TimeInterval,
        isrc: String? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.durationSeconds = durationSeconds
        self.isrc = isrc
    }
}

/// Shared track matching & scoring utility used by both `SpotifyCore` and `FlacCore`.
public enum TrackMatcher {
    public static func coreTitle(_ raw: String) -> String {
        var text = raw
        let pattern = #"\s*[\(\[]\s*(?:feat\.?|ft\.?|featuring|remaster(?:ed)?|official|audio|video|lyric(?:s)?|explicit|clean|deluxe|radio edit)[^\)\]]*[\)\]]"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
            let range = NSRange(text.startIndex..., in: text)
            text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func normalize(_ raw: String) -> String {
        let folded = raw
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
        let allowed = folded.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        return String(allowed)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    public static func primaryArtist(from artist: String) -> String {
        artist.split(separator: ",").first.map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? artist
    }

    public static func similarity(_ lhs: String, _ rhs: String) -> Double {
        let a = normalize(lhs)
        let b = normalize(rhs)
        if a.isEmpty && b.isEmpty { return 1.0 }
        if a.isEmpty || b.isEmpty { return 0.0 }
        if a == b { return 1.0 }
        let dist = YumaMath.levenshteinDistance(a, b)
        let maxLen = max(a.count, b.count)
        return max(0.0, 1.0 - (Double(dist) / Double(maxLen)))
    }

    public static func score(query: TrackQuery, candidate: TrackCandidate) -> Double {
        if let qISRC = query.isrc?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
           !qISRC.isEmpty,
           let cISRC = candidate.isrc?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
           qISRC == cISRC {
            return 100.0
        }

        let titleScore = max(
            similarity(query.title, candidate.title),
            similarity(coreTitle(query.title), coreTitle(candidate.title))
        )
        let artistScore = max(
            similarity(query.artist, candidate.artist),
            similarity(primaryArtist(from: query.artist), primaryArtist(from: candidate.artist))
        )

        var durationPenalty = 0.0
        if let qDur = query.durationSeconds, qDur > 0, candidate.durationSeconds > 0 {
            let delta = abs(qDur - candidate.durationSeconds)
            if delta <= 3 {
                durationPenalty = 0.0
            } else if delta <= 10 {
                durationPenalty = 0.1
            } else if delta <= 25 {
                durationPenalty = 0.25
            } else {
                durationPenalty = 0.6
            }
        }

        return max(0.0, (titleScore * 0.60 + artistScore * 0.40) - durationPenalty)
    }

    public static func bestMatch(query: TrackQuery, candidates: [TrackCandidate], minScore: Double = 0.58) -> TrackCandidate? {
        candidates
            .map { ($0, score(query: query, candidate: $0)) }
            .filter { $0.1 >= minScore }
            .max { $0.1 < $1.1 }?
            .0
    }
}
