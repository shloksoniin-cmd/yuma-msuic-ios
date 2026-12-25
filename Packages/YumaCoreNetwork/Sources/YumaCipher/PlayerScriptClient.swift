import Foundation
import YumaCore
import YumaTransport

public struct RawPlayerScript: Codable, Equatable, Sendable {
    public let playerId: String
    public let source: String
    public let url: String
    public let sha256: String
    public let fetchedAt: Date

    public init(playerId: String, source: String, url: String, sha256: String, fetchedAt: Date = Date()) {
        self.playerId = playerId
        self.source = source
        self.url = url
        self.sha256 = sha256
        self.fetchedAt = fetchedAt
    }
}

public protocol PlayerScriptProviding: Sendable {
    func getPlayerScript(videoId: String?, forceRefresh: Bool) async throws -> RawPlayerScript
}

/// Discovers and caches YouTube's `player_es6.vflset/.../base.js` mirroring Android's `PlayerScriptClient.kt`.
public actor PlayerScriptClient: PlayerScriptProviding {
    public static let youtubeOrigin = "https://www.youtube.com"
    public static let iframeAPIURL = "https://www.youtube.com/iframe_api"
    public static let defaultRefreshInterval: TimeInterval = 6 * 60 * 60
    public static let maxDiscoveryBytes = 1_000_000
    public static let maxPlayerBytes = 5_000_000
    public static let userAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36"

    private let http: HTTPPerforming
    private let refreshInterval: TimeInterval
    private let cacheFileURL: URL?
    private var memoryCache: RawPlayerScript?

    public init(
        http: HTTPPerforming = URLSessionHTTPClient(session: HTTPTransportFactory.makeSession(timeout: 30, resourceTimeout: 45)),
        cacheDirectory: URL? = nil,
        refreshInterval: TimeInterval = PlayerScriptClient.defaultRefreshInterval
    ) {
        self.http = http
        self.refreshInterval = refreshInterval
        self.cacheFileURL = cacheDirectory?.appendingPathComponent("active_player.json")
    }

    public func getPlayerScript(videoId: String? = nil, forceRefresh: Bool = false) async throws -> RawPlayerScript {
        if !forceRefresh {
            if let cached = memoryCache, Date().timeIntervalSince(cached.fetchedAt) < refreshInterval {
                return cached
            }
            if let disk = loadFromDisk(), Date().timeIntervalSince(disk.fetchedAt) < refreshInterval {
                memoryCache = disk
                return disk
            }
        }

        let playerURLString = try await discoverPlayerURL(videoId: videoId)
        guard let playerURL = URL(string: playerURLString) else {
            throw CipherEngineError.invalidScript
        }
        var request = URLRequest(url: playerURL)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/javascript,text/html;q=0.9,*/*;q=0.1", forHTTPHeaderField: "Accept")

        let (data, response) = try await http.data(for: request)
        guard (200..<300).contains(response.statusCode),
              data.count <= Self.maxPlayerBytes,
              let source = String(data: data, encoding: .utf8),
              !source.isEmpty else {
            throw CipherEngineError.invalidScript
        }

        let playerId = Self.extractPlayerId(from: playerURLString) ?? "unknown"
        let sha = YumaCrypto.sha256Hex(data)
        let artifact = RawPlayerScript(playerId: playerId, source: source, url: playerURLString, sha256: sha, fetchedAt: Date())
        memoryCache = artifact
        saveToDisk(artifact)
        return artifact
    }

    private func discoverPlayerURL(videoId: String?) async throws -> String {
        if let iframeURL = URL(string: Self.iframeAPIURL),
           let iframeText = try? await fetchText(url: iframeURL),
           let discovered = Self.extractPlayerURL(from: iframeText) {
            return discovered
        }

        if let videoId = videoId, Self.isValidVideoId(videoId),
           let embedURL = URL(string: "\(Self.youtubeOrigin)/embed/\(videoId)"),
           let embedText = try? await fetchText(url: embedURL),
           let discovered = Self.extractPlayerURL(from: embedText) {
            return discovered
        }

        throw CipherEngineError.invalidScript
    }

    private func fetchText(url: URL) async throws -> String {
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/javascript,text/html;q=0.9,*/*;q=0.1", forHTTPHeaderField: "Accept")
        let (data, response) = try await http.data(for: request)
        guard (200..<300).contains(response.statusCode),
              data.count <= Self.maxDiscoveryBytes,
              let text = String(data: data, encoding: .utf8) else {
            throw CipherEngineError.invalidScript
        }
        return text
    }

    public static func isValidVideoId(_ id: String) -> Bool {
        id.range(of: #"^[A-Za-z0-9_-]{11}$"#, options: .regularExpression) != nil
    }

    public static func extractPlayerId(from url: String) -> String? {
        firstCapture(in: url, pattern: #"/s/player/([A-Za-z0-9_-]+)/"#)
    }

    public static func extractPlayerURL(from htmlOrJS: String) -> String? {
        let pathPatterns = [
            #"["']([^"']*(?:/|\\/)s(?:/|\\/)player(?:/|\\/)[A-Za-z0-9_-]+(?:/|\\/)[^"']*base\.js)["']"#,
            #"(?:jsUrl|PLAYER_JS_URL|jsPath|script)["']?\s*:\s*["']([^"']+base\.js)["']"#,
            #"src\s*=\s*["']([^"']+/s/player/[^"']+base\.js)["']"#
        ]
        var rawPath: String?
        for pattern in pathPatterns {
            if let match = firstCapture(in: htmlOrJS, pattern: pattern) {
                rawPath = match
                break
            }
        }
        if rawPath == nil, let playerId = firstCapture(in: htmlOrJS, pattern: #"\\?/s\\?/player\\?/([A-Za-z0-9_-]+)\\?/"#) {
            rawPath = "/s/player/\(playerId)/player_es6.vflset/en_US/base.js"
        }
        guard let discovered = rawPath else { return nil }
        return normalizePlayerPath(discovered)
    }

    public static func normalizePlayerPath(_ discovered: String) -> String {
        let unescaped = discovered
            .replacingOccurrences(of: "\\/", with: "/")
            .replacingOccurrences(of: "/player_ias.vflset/", with: "/player_es6.vflset/")
        if unescaped.hasPrefix("http") {
            return unescaped
        }
        if unescaped.hasPrefix("//") {
            return "https:\(unescaped)"
        }
        return "\(youtubeOrigin)\(unescaped.hasPrefix("/") ? "" : "/")\(unescaped)"
    }

    private func loadFromDisk() -> RawPlayerScript? {
        guard let url = cacheFileURL,
              let data = try? Data(contentsOf: url),
              data.count <= 8_000_000,
              let artifact = try? JSONDecoder().decode(RawPlayerScript.self, from: data),
              YumaCrypto.sha256Hex(artifact.source) == artifact.sha256 else {
            return nil
        }
        return artifact
    }

    private func saveToDisk(_ artifact: RawPlayerScript) {
        guard let url = cacheFileURL,
              let data = try? JSONEncoder().encode(artifact),
              data.count <= 8_000_000 else {
            return
        }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    static func firstCapture(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges >= 2,
              let captureRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[captureRange])
    }
}
