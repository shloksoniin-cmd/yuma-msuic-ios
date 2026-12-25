import Foundation
import YumaCore
import YumaTransport

public enum MonochromeServerKind: String, Codable, Sendable {
    case streamer
    case relay
}

public struct MonochromeServer: Equatable, Codable, Sendable {
    public let url: String
    public let kind: MonochromeServerKind
    public let label: String

    public init(url: String, kind: MonochromeServerKind, label: String? = nil) {
        let trimmed = url.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.url = trimmed
        self.kind = kind
        self.label = label ?? URL(string: trimmed)?.host ?? trimmed
    }

    public static let defaultStreamer = MonochromeServer(
        url: FlacEndpoints.defaultMonochromeStreamer,
        kind: .streamer,
        label: "tracks.monochrome.st"
    )
}

public struct MonochromeSessionRecord: Codable, Equatable, Sendable {
    public let session: String
    public let expiresAt: Date

    public init(session: String, expiresAt: Date) {
        self.session = session
        self.expiresAt = expiresAt
    }

    public func isValid(now: Date = Date()) -> Bool {
        !session.isEmpty && now < expiresAt
    }
}

public protocol MonochromeSessionStoring: Sendable {
    func loadSession() -> MonochromeSessionRecord?
    func saveSession(_ record: MonochromeSessionRecord?)
}

/// Monochrome FLAC provider supporting both `Streamer` and `Relay` protocols,
/// `Range: bytes=0-41` `fLaC` magic-byte header validation, 10m down cooldown, and 30m miss cache.
public final class MonochromeStreamProvider: FlacStreamProvider, @unchecked Sendable {
    public let providerID: FlacProviderID = .monochrome

    public static let userAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36"
    public static let sessionHosts: Set<String> = [
        "apiv2.monochrome.st", "apiv2n2.monochrome.st", "search-api.monochrome.st", "tracks.monochrome.st", "senl.monochrome.st"
    ]
    public static let defaultTTLSeconds: TimeInterval = 30 * 60
    public static let missMemorySeconds: TimeInterval = 30 * 60
    public static let downCooldownSeconds: TimeInterval = 10 * 60

    private let http: HTTPPerforming
    private let servers: [MonochromeServer]
    private let sessionStore: MonochromeSessionStoring?
    private let state = MonochromeRuntimeState()

    public init(
        http: HTTPPerforming = URLSessionHTTPClient(),
        servers: [MonochromeServer] = [.defaultStreamer],
        sessionStore: MonochromeSessionStoring? = nil
    ) {
        self.http = http
        self.servers = servers.isEmpty ? [.defaultStreamer] : servers
        self.sessionStore = sessionStore
    }

    public func resolve(title: String, artist: String, isrc: String?, quality: FlacQuality) async throws -> ResolvedStream? {
        let queryText = "\(TrackMatcher.primaryArtist(from: artist)) \(TrackMatcher.coreTitle(title))".trimmingCharacters(in: .whitespaces)
        guard !queryText.isEmpty else { return nil }
        let missKey = "\(queryText.lowercased())|\(isrc ?? "")"
        if await state.isMiss(key: missKey) { return nil }

        let target = TrackQuery(title: title, artist: artist, isrc: isrc)

        for server in servers {
            if await state.isDown(serverURL: server.url) { continue }
            do {
                let candidates = try await search(server: server, query: queryText)
                guard let best = TrackMatcher.bestMatch(query: target, candidates: candidates) else {
                    continue
                }
                if let stream = try await openStream(server: server, trackId: best.id) {
                    return stream
                }
            } catch {
                await state.markDown(serverURL: server.url)
            }
        }
        await state.markMiss(key: missKey)
        return nil
    }

    private func search(server: MonochromeServer, query: String) async throws -> [TrackCandidate] {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return [] }
        let urlString: String
        switch server.kind {
        case .streamer: urlString = "\(server.url)/search/tracks?q=\(encoded)&limit=8"
        case .relay: urlString = "\(server.url)/search?q=\(encoded)&n=8"
        }
        guard let url = URL(string: urlString) else { return [] }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        if server.kind == .relay {
            request.setValue("relay/2", forHTTPHeaderField: "X-Relay-Client")
        }

        let (data, response) = try await http.data(for: request)
        guard (200..<300).contains(response.statusCode) else {
            throw HTTPClientError.httpStatus(code: response.statusCode, body: "", retryAfterSeconds: response.retryAfterSeconds)
        }
        return Self.parseSearchResponse(data: data, kind: server.kind)
    }

    private func openStream(server: MonochromeServer, trackId: String) async throws -> ResolvedStream? {
        let host = URL(string: server.url)?.host?.lowercased() ?? ""
        let needsSession = server.kind == .streamer && Self.sessionHosts.contains(host)
        var sessionToken = needsSession ? sessionStore?.loadSession()?.session : nil

        let streamURLString: String
        switch server.kind {
        case .streamer:
            if let token = sessionToken, !token.isEmpty,
               let enc = token.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                streamURLString = "\(server.url)/track/\(trackId)?s=\(enc)"
            } else {
                streamURLString = "\(server.url)/track/\(trackId)"
            }
        case .relay:
            let encId = trackId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trackId
            streamURLString = "\(server.url)/s/\(encId)?q=flac"
        }
        guard let url = URL(string: streamURLString) else { return nil }

        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("bytes=0-41", forHTTPHeaderField: "Range")
        if server.kind == .relay {
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue("relay/2", forHTTPHeaderField: "X-Relay-Client")
        }

        let (headData, response) = try await http.data(for: request)
        if response.statusCode == 401 && needsSession {
            sessionStore?.saveSession(nil)
            sessionToken = nil
            return nil
        }
        guard (200..<300).contains(response.statusCode) else { return nil }

        let finalURL: URL
        if server.kind == .relay {
            guard let relayHeader = response.header(named: "X-Relay-Stream"),
                  let origin = Self.origin(of: server.url),
                  relayHeader.hasPrefix("\(origin)/"),
                  let relayURL = URL(string: relayHeader) else {
                return nil
            }
            finalURL = relayURL
        } else {
            finalURL = url
        }

        guard FlacHeaderParser.isValidFlacMagic(headData) else { return nil }
        let info = FlacHeaderParser.parse(head: headData)
        return ResolvedStream(
            url: finalURL,
            source: .flac,
            mimeType: "audio/flac",
            bitrate: (info?.bitsPerSample ?? 16) > 16 ? 2_304_000 : 1_411_000,
            sampleRate: info?.sampleRate ?? 44_100,
            bitsPerSample: info?.bitsPerSample ?? 16,
            perceptualLoudnessDb: nil,
            expiresAt: Date().addingTimeInterval(Self.defaultTTLSeconds),
            origin: "monochrome:\(server.kind.rawValue)",
            headers: ["User-Agent": Self.userAgent]
        )
    }

    public static func parseSearchResponse(data: Data, kind: MonochromeServerKind) -> [TrackCandidate] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        let arrayKey = kind == .streamer ? "tracks" : "data"
        guard let items = root[arrayKey] as? [[String: Any]] else { return [] }

        return items.compactMap { item in
            if kind == .streamer, let playable = item["playable"] as? Bool, !playable {
                return nil
            }
            let id = (item["trackId"] as? String) ?? (item["id"] as? String) ?? (item["id"] as? NSNumber)?.stringValue
            guard let trackId = id, !trackId.isEmpty,
                  let title = item["title"] as? String, !title.isEmpty else {
                return nil
            }
            let artist: String
            if kind == .streamer {
                artist = (item["artistNames"] as? [String])?.joined(separator: ", ") ?? ""
            } else {
                let raw = item["artist"] as? String ?? ""
                artist = raw.replacingOccurrences(of: #"(?<! )&(?! )"#, with: ", ", options: .regularExpression)
            }
            let rawDur = (item["duration"] as? NSNumber)?.doubleValue ?? 0
            let durationSec = rawDur > 10_000 ? rawDur / 1000.0 : rawDur
            let album = (item["albumTitle"] as? String) ?? (item["releaseTitle"] as? String) ?? (item["album"] as? String)
            return TrackCandidate(
                id: trackId,
                title: title,
                artist: artist,
                album: album?.isEmpty == true ? nil : album,
                durationSeconds: durationSec,
                isrc: item["isrc"] as? String
            )
        }
    }

    private static func origin(of urlString: String) -> String? {
        guard let comps = URLComponents(string: urlString),
              let scheme = comps.scheme,
              let host = comps.host else {
            return nil
        }
        let port = comps.port.map { ":\($0)" } ?? ""
        return "\(scheme)://\(host)\(port)"
    }
}

private actor MonochromeRuntimeState {
    private var misses: [String: Date] = [:]
    private var downUntil: [String: Date] = [:]

    func isMiss(key: String, now: Date = Date()) -> Bool {
        guard let expiry = misses[key] else { return false }
        if now >= expiry { misses.removeValue(forKey: key); return false }
        return true
    }

    func markMiss(key: String, now: Date = Date()) {
        misses[key] = now.addingTimeInterval(MonochromeStreamProvider.missMemorySeconds)
    }

    func isDown(serverURL: String, now: Date = Date()) -> Bool {
        guard let expiry = downUntil[serverURL] else { return false }
        if now >= expiry { downUntil.removeValue(forKey: serverURL); return false }
        return true
    }

    func markDown(serverURL: String, now: Date = Date()) {
        downUntil[serverURL] = now.addingTimeInterval(MonochromeStreamProvider.downCooldownSeconds)
    }
}
