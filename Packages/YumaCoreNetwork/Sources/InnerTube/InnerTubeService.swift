import Foundation
import YumaCipher
import YumaCore
import YumaTransport

public enum InnerTubeError: Error, Equatable, Sendable {
    case invalidResponse(String)
    case unplayable(String)
    case noAudioFormat
    case allClientsFailed
}

/// Native Swift InnerTube client supporting search, Quick Picks (`FEmusic_home`),
/// Related/Up Next radio, and AAC/M4A-preferred stream resolution with `YumaCipher`.
public final class InnerTubeService: InnerTubeServicing, @unchecked Sendable {
    private let http: HTTPPerforming
    private let authStore: AuthSessionStore
    private let cipherEngine: CipherEngine
    private let gl: String
    private let hl: String

    public init(
        http: HTTPPerforming = URLSessionHTTPClient(session: HTTPTransportFactory.makeSession(timeout: 15, resourceTimeout: 30)),
        authStore: AuthSessionStore = AuthSessionStore(),
        cipherEngine: CipherEngine = JSCoreCipherEngine(),
        gl: String = "US",
        hl: String = "en"
    ) {
        self.http = http
        self.authStore = authStore
        self.cipherEngine = cipherEngine
        self.gl = gl
        self.hl = hl
    }

    public func fetchVisitorData(forceRefresh: Bool = false) async throws -> String {
        let state = await authStore.currentState()
        if !forceRefresh, let existing = state.visitorData, !existing.isEmpty {
            return existing
        }
        guard let url = URL(string: InnerTubeEndpoints.swJsData) else {
            throw InnerTubeError.invalidResponse("Invalid sw.js_data URL")
        }
        var request = URLRequest(url: url)
        request.setValue(InnerTubeClientProfile.webRemix.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await http.data(for: request)
        guard (200..<300).contains(response.statusCode),
              let raw = String(data: data, encoding: .utf8),
              let extracted = VisitorDataExtractor.extract(fromSwJsData: raw) else {
            throw InnerTubeError.invalidResponse("Unable to extract visitorData")
        }
        await authStore.setVisitorData(extracted)
        return extracted
    }

    public func search(query: String) async throws -> [TrackSummary] {
        let (items, _) = try await search(query: query, filter: .songs, continuation: nil)
        return items
    }

    public func search(
        query: String,
        filter: InnerTubeSearchFilter? = .songs,
        continuation: String? = nil
    ) async throws -> ([TrackSummary], String?) {
        var urlString = "\(InnerTubeEndpoints.musicAPI)search?prettyPrint=false"
        if let continuation = continuation {
            let encoded = continuation.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? continuation
            urlString += "&continuation=\(encoded)&ctoken=\(encoded)"
        }
        let state = await authStore.currentState()
        var body: [String: Any] = ["context": makeContext(client: .webRemix, auth: state, includeDataSyncId: false)]
        if continuation == nil {
            body["query"] = query
            if let filter = filter {
                body["params"] = filter.rawValue
            }
        }
        let (data, httpResp) = try await postJSON(urlString: urlString, client: .webRemix, body: body, auth: state, setLogin: false)
        if httpResp.statusCode == 403 && !state.hasLoginCookie {
            _ = try? await fetchVisitorData(forceRefresh: true)
            let refreshed = await authStore.currentState()
            let (retryData, _) = try await postJSON(urlString: urlString, client: .webRemix, body: body, auth: refreshed, setLogin: false)
            return try InnerTubeParsers.parseSearchResponse(data: retryData)
        }
        guard (200..<300).contains(httpResp.statusCode) else {
            throw HTTPClientError.httpStatus(code: httpResp.statusCode, body: "", retryAfterSeconds: httpResp.retryAfterSeconds)
        }
        return try InnerTubeParsers.parseSearchResponse(data: data)
    }

    public func homeQuickPicks(params: String? = nil, continuation: String? = nil) async throws -> InnerTubeBrowseResult {
        let state = await authStore.currentState()
        var body: [String: Any] = ["context": makeContext(client: .webRemix, auth: state, includeDataSyncId: state.hasPlaybackLoginContext)]
        if let continuation = continuation {
            body["continuation"] = continuation
        } else {
            body["browseId"] = InnerTubeEndpoints.homeBrowseId
            if let params = params { body["params"] = params }
        }
        let urlString = "\(InnerTubeEndpoints.musicAPI)browse?prettyPrint=false"
        let (data, httpResp) = try await postJSON(urlString: urlString, client: .webRemix, body: body, auth: state, setLogin: state.hasLoginCookie)
        guard (200..<300).contains(httpResp.statusCode) else {
            throw HTTPClientError.httpStatus(code: httpResp.statusCode, body: "", retryAfterSeconds: httpResp.retryAfterSeconds)
        }
        return try InnerTubeParsers.parseHomeBrowseResponse(data: data)
    }

    public func upNextRadio(
        videoId: String,
        playlistId: String? = nil,
        params: String? = nil,
        continuation: String? = nil
    ) async throws -> InnerTubeNextResult {
        let state = await authStore.currentState()
        var body: [String: Any] = [
            "context": makeContext(client: .webRemix, auth: state, includeDataSyncId: state.hasLoginCookie, overrideGL: "US", overrideHL: "en"),
            "videoId": videoId,
            "enablePersistentPlaylistPanel": true,
            "isAudioOnly": true
        ]
        if let playlistId = playlistId {
            body["playlistId"] = playlistId
        } else {
            body["playlistId"] = "RDAMVM\(videoId)"
        }
        if let params = params { body["params"] = params }
        if let continuation = continuation { body["continuation"] = continuation }

        let urlString = "\(InnerTubeClientProfile.webRemix.apiURL(endpoint: "next"))?prettyPrint=false"
        let (data, httpResp) = try await postJSON(urlString: urlString, client: .webRemix, body: body, auth: state, setLogin: state.hasLoginCookie)
        guard (200..<300).contains(httpResp.statusCode) else {
            throw HTTPClientError.httpStatus(code: httpResp.statusCode, body: "", retryAfterSeconds: httpResp.retryAfterSeconds)
        }
        return try InnerTubeParsers.parseNextResponse(data: data)
    }

    public func resolveStream(videoId: String, preferAAC: Bool = true) async throws -> ResolvedStream {
        let state = await authStore.currentState()
        var lastError: Error = InnerTubeError.allClientsFailed

        for client in InnerTubeClientProfile.streamFallbackLadder {
            do {
                let sts: Int? = client.useSignatureTimestamp ? try? await cipherEngine.signatureTimestamp(videoId: videoId) : nil
                let payload = try await fetchPlayer(videoId: videoId, client: client, auth: state, signatureTimestamp: sts)
                guard payload.playabilityStatus == "OK" else {
                    lastError = InnerTubeError.unplayable(payload.playabilityReason ?? payload.playabilityStatus)
                    continue
                }
                guard let format = InnerTubeParsers.selectBestAudioFormat(from: payload, preferAAC: preferAAC) else {
                    lastError = InnerTubeError.noAudioFormat
                    continue
                }

                var resolvedURL: URL
                if let cipher = format.signatureCipher {
                    resolvedURL = try await cipherEngine.resolveStreamURL(videoId: videoId, signatureCipher: cipher)
                } else if let rawURL = format.url, let url = URL(string: rawURL) {
                    resolvedURL = try await cipherEngine.transformNParameter(videoId: videoId, url: url)
                } else {
                    lastError = InnerTubeError.noAudioFormat
                    continue
                }

                if client.useWebPoTokens, let pot = state.poTokenGvs ?? state.poToken, !pot.isEmpty {
                    resolvedURL = Self.appendingPoToken(pot, to: resolvedURL)
                }

                let expiresAt = Self.parseExpiry(from: resolvedURL)
                    ?? Date().addingTimeInterval(TimeInterval(max(60, payload.expiresInSeconds)))

                return ResolvedStream(
                    url: resolvedURL,
                    source: .ytMusic,
                    mimeType: format.mimeType,
                    bitrate: format.bitrate,
                    sampleRate: format.sampleRate,
                    bitsPerSample: nil,
                    perceptualLoudnessDb: payload.perceptualLoudnessDb ?? payload.loudnessDb,
                    expiresAt: expiresAt,
                    origin: "innertube:\(client.name)",
                    headers: ["User-Agent": client.userAgent]
                )
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func fetchPlayer(
        videoId: String,
        client: InnerTubeClientProfile,
        auth: PlaybackAuthState,
        signatureTimestamp: Int?
    ) async throws -> InnerTubePlayerPayload {
        let includeLogin = client.loginSupported && auth.hasLoginCookie
        let includeDataSync = includeLogin && auth.hasPlaybackLoginContext

        var context = makeContext(client: client, auth: auth, includeDataSyncId: includeDataSync)
        if client.isEmbedded {
            context["thirdParty"] = ["embedUrl": "https://www.youtube.com/watch?v=\(videoId)"]
        }

        var body: [String: Any] = [
            "context": context,
            "videoId": videoId
        ]
        if client.useSignatureTimestamp, let sts = signatureTimestamp {
            body["playbackContext"] = [
                "contentPlaybackContext": ["signatureTimestamp": sts]
            ]
        }
        if client.useWebPoTokens, let pot = auth.poTokenPlayer ?? auth.poToken, !pot.isEmpty {
            body["serviceIntegrityDimensions"] = ["poToken": pot]
        }

        let urlString = "\(client.apiURL(endpoint: "player"))?prettyPrint=false"
        let (data, httpResp) = try await postJSON(urlString: urlString, client: client, body: body, auth: auth, setLogin: includeLogin)
        if httpResp.statusCode == 400 && includeLogin {
            let text = String(data: data, encoding: .utf8) ?? ""
            if (text.contains("INVALID_ARGUMENT") || text.lowercased().contains("invalid argument")) && !text.contains("Origin doesn't match Host") {
                body["context"] = makeContext(client: client, auth: auth, includeDataSyncId: false)
                let (retryData, retryResp) = try await postJSON(urlString: urlString, client: client, body: body, auth: auth, setLogin: false)
                guard (200..<300).contains(retryResp.statusCode) else {
                    throw HTTPClientError.httpStatus(code: retryResp.statusCode, body: "", retryAfterSeconds: retryResp.retryAfterSeconds)
                }
                return try InnerTubeParsers.parsePlayerResponse(data: retryData)
            }
        }
        guard (200..<300).contains(httpResp.statusCode) else {
            throw HTTPClientError.httpStatus(code: httpResp.statusCode, body: "", retryAfterSeconds: httpResp.retryAfterSeconds)
        }
        return try InnerTubeParsers.parsePlayerResponse(data: data)
    }

    private func makeContext(
        client: InnerTubeClientProfile,
        auth: PlaybackAuthState,
        includeDataSyncId: Bool,
        overrideGL: String? = nil,
        overrideHL: String? = nil
    ) -> [String: Any] {
        var clientObj: [String: Any] = [
            "clientName": client.name,
            "clientVersion": client.version,
            "gl": overrideGL ?? gl,
            "hl": overrideHL ?? hl
        ]
        if let osName = client.osName { clientObj["osName"] = osName }
        if let osVersion = client.osVersion { clientObj["osVersion"] = osVersion }
        if let deviceMake = client.deviceMake { clientObj["deviceMake"] = deviceMake }
        if let deviceModel = client.deviceModel { clientObj["deviceModel"] = deviceModel }
        if let sdk = client.androidSdkVersion { clientObj["androidSdkVersion"] = sdk }
        if let visitorData = auth.visitorData, !visitorData.isEmpty { clientObj["visitorData"] = visitorData }

        var userObj: [String: Any] = ["lockedSafetyMode": false]
        if client.loginSupported && includeDataSyncId, let dataSyncId = auth.dataSyncId, !dataSyncId.isEmpty {
            userObj["onBehalfOfUser"] = dataSyncId
        }

        return [
            "client": clientObj,
            "request": [
                "internalExperimentFlags": [] as [String],
                "useSsl": true
            ],
            "user": userObj
        ]
    }

    private func postJSON(
        urlString: String,
        client: InnerTubeClientProfile,
        body: [String: Any],
        auth: PlaybackAuthState,
        setLogin: Bool
    ) async throws -> (Data, HTTPURLResponse) {
        guard let url = URL(string: urlString) else {
            throw HTTPClientError.invalidURL(urlString)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "X-Goog-Api-Format-Version")
        request.setValue(client.clientId, forHTTPHeaderField: "X-YouTube-Client-Name")
        request.setValue(client.version, forHTTPHeaderField: "X-YouTube-Client-Version")
        request.setValue(client.requestOrigin, forHTTPHeaderField: "Origin")
        request.setValue(client.requestOrigin, forHTTPHeaderField: "X-Origin")
        request.setValue(client.requestReferer, forHTTPHeaderField: "Referer")
        request.setValue(client.userAgent, forHTTPHeaderField: "User-Agent")
        let lang = hl.contains("-") ? hl : "\(hl)-\(gl),\(hl);q=0.9"
        request.setValue(lang, forHTTPHeaderField: "Accept-Language")
        if let visitor = auth.visitorData, !visitor.isEmpty {
            request.setValue(visitor, forHTTPHeaderField: "X-Goog-Visitor-Id")
        }
        if setLogin && client.loginSupported, let cookie = auth.cookie, !cookie.isEmpty {
            request.setValue(cookie, forHTTPHeaderField: "cookie")
            if let sapisidHash = auth.sapisidHashHeader(origin: client.requestOrigin) {
                request.setValue(sapisidHash, forHTTPHeaderField: "Authorization")
            }
        }
        return try await http.data(for: request)
    }

    private static func appendingPoToken(_ token: String, to url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        var items = components.queryItems ?? []
        items.append(URLQueryItem(name: "pot", value: token))
        components.queryItems = items
        return components.url ?? url
    }

    public static func parseExpiry(from url: URL) -> Date? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let raw = components.queryItems?.first(where: { $0.name == "expire" })?.value,
              let seconds = TimeInterval(raw) else {
            return nil
        }
        return Date(timeIntervalSince1970: seconds)
    }
}
