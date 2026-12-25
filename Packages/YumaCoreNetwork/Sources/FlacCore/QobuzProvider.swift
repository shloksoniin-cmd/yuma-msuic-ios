import Foundation
import YumaCore
import YumaTransport

public enum QobuzFormatID {
    public static func from(quality: FlacQuality) -> Int {
        switch quality {
        case .cd: return 6
        case .hiRes: return 7
        case .max: return 27
        }
    }
}

/// Exact MD5 signer matching `QbdlxSigner.kt`.
public enum QobuzSigner {
    public static func signGetFileURL(
        timestampSeconds: Int64,
        trackId: Int64,
        formatId: Int,
        appSecret: String
    ) -> String {
        let payload = "trackgetFileUrlformat_id\(formatId)intentstreamtrack_id\(trackId)\(timestampSeconds)\(appSecret)"
        return YumaCrypto.md5Hex(payload)
    }

    public static func signLyricsURL(
        timestampSeconds: Int64,
        trackId: Int64,
        appSecret: String
    ) -> String {
        let payload = "tracklyricsUrltrack_id\(trackId)\(timestampSeconds)\(appSecret)"
        return YumaCrypto.md5Hex(payload)
    }

    public static func parseExpiry(from url: URL) -> Date? {
        let raw = url.absoluteString
        guard let regex = try? NSRegularExpression(pattern: #"[?&]etsp=(\d+)"#),
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              let range = Range(match.range(at: 1), in: raw),
              let seconds = TimeInterval(raw[range]) else {
            return nil
        }
        return Date(timeIntervalSince1970: seconds)
    }
}

public struct QobuzCredentials: Codable, Equatable, Sendable {
    public let userAuthToken: String
    public let appId: String
    public let appSecret: String
    public let country: String?

    public init(userAuthToken: String, appId: String, appSecret: String, country: String? = nil) {
        self.userAuthToken = userAuthToken
        self.appId = appId
        self.appSecret = appSecret
        self.country = country
    }
}

public protocol QobuzCredentialProviding: Sendable {
    func currentCredentials() async -> QobuzCredentials?
    func markTokenDead(_ token: String) async
}

/// Scrapes `app_id` and `app_secret` from `https://open.qobuz.com/` JS bundles.
public enum QobuzWebCredentialsClient {
    public static let origin = "https://open.qobuz.com"
    public static let userAgent = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36"

    public static func extractCredentials(fromJS text: String) -> (appId: String, appSecret: String)? {
        let pattern = #"app_id:"(\d{9})",app_secret:"([a-f0-9]{32})""#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges >= 3,
              let idRange = Range(match.range(at: 1), in: text),
              let secretRange = Range(match.range(at: 2), in: text) else {
            return nil
        }
        return (String(text[idRange]), String(text[secretRange]))
    }

    public static func extractChunkPaths(fromHTML html: String) -> [String] {
        let pattern = #"/resources/[^"']+\.js"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: html, range: NSRange(html.startIndex..., in: html)).compactMap { match in
            Range(match.range, in: html).map { String(html[$0]) }
        }
    }
}

public final class QobuzStreamProvider: FlacStreamProvider, @unchecked Sendable {
    public let providerID: FlacProviderID = .qobuz
    public static let userAgent = "Mozilla/5.0 (Linux; Android 15) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/149.0.0.0 Mobile Safari/537.36"

    private let http: HTTPPerforming
    private let credentialProvider: QobuzCredentialProviding

    public init(http: HTTPPerforming = URLSessionHTTPClient(), credentialProvider: QobuzCredentialProviding) {
        self.http = http
        self.credentialProvider = credentialProvider
    }

    public func resolve(title: String, artist: String, isrc: String?, quality: FlacQuality) async throws -> ResolvedStream? {
        guard let creds = await credentialProvider.currentCredentials(),
              !creds.userAuthToken.isEmpty,
              !creds.appId.isEmpty,
              !creds.appSecret.isEmpty else {
            return nil
        }

        let queryText = "\(TrackMatcher.primaryArtist(from: artist)) \(TrackMatcher.coreTitle(title))".trimmingCharacters(in: .whitespaces)
        guard let enc = queryText.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let searchURL = URL(string: "\(FlacEndpoints.qobuzAPIBase)catalog/search?query=\(enc)&type=tracks&limit=10&app_id=\(creds.appId)") else {
            return nil
        }

        let (searchData, searchResp) = try await get(url: searchURL, creds: creds)
        if searchResp.statusCode == 401 || (searchResp.statusCode == 403 && String(data: searchData, encoding: .utf8)?.uppercased().contains("USER_BLOCKED") == true) {
            await credentialProvider.markTokenDead(creds.userAuthToken)
            return nil
        }
        guard (200..<300).contains(searchResp.statusCode) else { return nil }

        let candidates = Self.parseSearchCandidates(data: searchData)
        let target = TrackQuery(title: title, artist: artist, isrc: isrc)
        guard let best = TrackMatcher.bestMatch(query: target, candidates: candidates),
              let trackId = Int64(best.id) else {
            return nil
        }

        let formatId = QobuzFormatID.from(quality: quality)
        let ts = Int64(Date().timeIntervalSince1970)
        let sig = QobuzSigner.signGetFileURL(timestampSeconds: ts, trackId: trackId, formatId: formatId, appSecret: creds.appSecret)
        guard let fileURL = URL(string: "\(FlacEndpoints.qobuzAPIBase)track/getFileUrl?track_id=\(trackId)&format_id=\(formatId)&app_id=\(creds.appId)&request_ts=\(ts)&request_sig=\(sig)&intent=stream") else {
            return nil
        }

        let (fileData, fileResp) = try await get(url: fileURL, creds: creds)
        if fileResp.statusCode == 401 {
            await credentialProvider.markTokenDead(creds.userAuthToken)
            return nil
        }
        guard (200..<300).contains(fileResp.statusCode) else { return nil }

        switch Self.classifyFileURLResponse(data: fileData) {
        case .tokenDead:
            await credentialProvider.markTokenDead(creds.userAuthToken)
            return nil
        case .regionLocked:
            return nil
        case let .ok(url, bitDepth, sampleRateHz):
            return ResolvedStream(
                url: url,
                source: .flac,
                mimeType: "audio/flac",
                bitrate: bitDepth > 16 ? 2_304_000 : 1_411_000,
                sampleRate: sampleRateHz,
                bitsPerSample: bitDepth,
                perceptualLoudnessDb: nil,
                expiresAt: QobuzSigner.parseExpiry(from: url) ?? Date().addingTimeInterval(30 * 60),
                origin: "qbdlx",
                headers: ["Referer": "https://music.youtube.com/"]
            )
        }
    }

    public enum FileURLClassification: Equatable, Sendable {
        case ok(url: URL, bitDepth: Int, sampleRateHz: Int)
        case tokenDead
        case regionLocked
    }

    public static func classifyFileURLResponse(data: Data) -> FileURLClassification {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .regionLocked
        }
        let formatId = obj["format_id"] as? Int ?? 0
        let sample = obj["sample"] as? Bool ?? false
        let restrictions = (obj["restrictions"] as? [[String: Any]]) ?? []
        let unauth = restrictions.contains { ($0["code"] as? String)?.lowercased() == "userunauthenticated" }
        if formatId == 5 || sample || unauth {
            return .tokenDead
        }
        guard let rawURL = obj["url"] as? String, !rawURL.isEmpty, formatId >= 6, let url = URL(string: rawURL) else {
            return .regionLocked
        }
        let bitDepth = obj["bit_depth"] as? Int ?? 16
        let samplingRateKHz = (obj["sampling_rate"] as? NSNumber)?.doubleValue ?? 44.1
        return .ok(url: url, bitDepth: bitDepth, sampleRateHz: Int(samplingRateKHz * 1000.0))
    }

    public static func parseSearchCandidates(data: Data) -> [TrackCandidate] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tracks = root["tracks"] as? [String: Any],
              let items = tracks["items"] as? [[String: Any]] else {
            return []
        }
        return items.compactMap { item in
            if let streamable = item["streamable"] as? Bool, !streamable { return nil }
            guard let id = (item["id"] as? NSNumber)?.int64Value, id > 0,
                  let title = item["title"] as? String, !title.isEmpty else {
                return nil
            }
            let artist = (item["performer"] as? [String: Any])?["name"] as? String ?? ""
            let duration = (item["duration"] as? NSNumber)?.doubleValue ?? 0
            return TrackCandidate(
                id: String(id),
                title: title,
                artist: artist,
                album: nil,
                durationSeconds: duration,
                isrc: item["isrc"] as? String
            )
        }
    }

    private func get(url: URL, creds: QobuzCredentials) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.setValue(creds.appId, forHTTPHeaderField: "X-App-Id")
        request.setValue(creds.userAuthToken, forHTTPHeaderField: "X-User-Auth-Token")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        return try await http.data(for: request)
    }
}
