import Foundation

public enum LyricsProviderID: String, Codable, CaseIterable, Sendable {
    case betterLyrics = "BETTER_LYRICS"
    case youLyPlus = "YOULY_PLUS"
    case lrcLib = "LRCLIB"
    case kuGou = "KUGOU"
    case simpMusic = "SIMPMUSIC"
    case unison = "UNISON"

    public static let defaultOrder: [LyricsProviderID] = [
        .betterLyrics, .youLyPlus, .lrcLib, .kuGou, .simpMusic, .unison
    ]
}

public enum LyricsSyncKind: String, Codable, Sendable {
    case wordSynced
    case lineSynced
    case plain
}

public struct LyricWordTiming: Identifiable, Hashable, Codable, Sendable {
    public let id: Int
    public let text: String
    public let startTimeMs: Int
    public let endTimeMs: Int
    public let isBackground: Bool

    public init(id: Int, text: String, startTimeMs: Int, endTimeMs: Int, isBackground: Bool = false) {
        self.id = id
        self.text = text
        self.startTimeMs = startTimeMs
        self.endTimeMs = endTimeMs
        self.isBackground = isBackground
    }
}

public struct LyricLine: Identifiable, Hashable, Codable, Sendable {
    public let id: Int
    public let startTimeMs: Int
    public let endTimeMs: Int
    public let text: String
    public let romanizedText: String?
    public let translatedText: String?
    public let words: [LyricWordTiming]
    public let isInstrumentalBreak: Bool

    public init(
        id: Int,
        startTimeMs: Int,
        endTimeMs: Int,
        text: String,
        romanizedText: String? = nil,
        translatedText: String? = nil,
        words: [LyricWordTiming] = [],
        isInstrumentalBreak: Bool = false
    ) {
        self.id = id
        self.startTimeMs = startTimeMs
        self.endTimeMs = endTimeMs
        self.text = text
        self.romanizedText = romanizedText
        self.translatedText = translatedText
        self.words = words
        self.isInstrumentalBreak = isInstrumentalBreak
    }
}

public struct LyricsDocument: Codable, Equatable, Sendable {
    public let provider: LyricsProviderID
    public let syncKind: LyricsSyncKind
    public let lines: [LyricLine]
    public let rawText: String

    public init(provider: LyricsProviderID, syncKind: LyricsSyncKind, lines: [LyricLine], rawText: String) {
        self.provider = provider
        self.syncKind = syncKind
        self.lines = lines
        self.rawText = rawText
    }
}
