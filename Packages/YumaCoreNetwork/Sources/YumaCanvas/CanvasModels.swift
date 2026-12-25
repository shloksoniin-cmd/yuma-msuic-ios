import Foundation

public enum CanvasSource: String, Codable, CaseIterable, Sendable {
    case all = "ALL"
    case betterLyrics = "BETTER_LYRICS"
    case appleMusic = "APPLE_MUSIC"
    case tidal = "TIDAL"
    case spotify = "SPOTIFY"
}

public struct CanvasArtwork: Codable, Equatable, Sendable {
    public let source: CanvasSource
    public let primaryURL: URL
    public let fallbackURL: URL?
    public let isVertical: Bool

    public init(source: CanvasSource, primaryURL: URL, fallbackURL: URL? = nil, isVertical: Bool = false) {
        self.source = source
        self.primaryURL = primaryURL
        self.fallbackURL = fallbackURL
        self.isVertical = isVertical
    }
}
