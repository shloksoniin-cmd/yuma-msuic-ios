import Foundation
import YumaCore

public struct InnerTubeAdaptiveFormat: Equatable, Sendable {
    public let itag: Int
    public let url: String?
    public let signatureCipher: String?
    public let mimeType: String
    public let codecs: String
    public let bitrate: Int
    public let sampleRate: Int?
    public let audioChannels: Int?
    public let contentLength: Int64?
    public let loudnessDb: Double?

    public var isAudioOnly: Bool {
        mimeType.lowercased().hasPrefix("audio/")
    }

    public var isAACMP4: Bool {
        let lowerMime = mimeType.lowercased()
        let lowerCodecs = codecs.lowercased()
        return lowerMime.hasPrefix("audio/mp4") || lowerCodecs.contains("mp4a")
    }
}

public struct InnerTubePlayerPayload: Equatable, Sendable {
    public let videoId: String
    public let title: String
    public let author: String
    public let durationSeconds: TimeInterval
    public let artworkURL: URL?
    public let playabilityStatus: String
    public let playabilityReason: String?
    public let expiresInSeconds: Int
    public let loudnessDb: Double?
    public let perceptualLoudnessDb: Double?
    public let adaptiveFormats: [InnerTubeAdaptiveFormat]
}

public struct InnerTubeHomeSection: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let items: [TrackSummary]

    public init(id: String, title: String, items: [TrackSummary]) {
        self.id = id
        self.title = title
        self.items = items
    }
}

public struct InnerTubeBrowseResult: Equatable, Sendable {
    public let sections: [InnerTubeHomeSection]
    public let continuation: String?
}

public struct InnerTubeNextResult: Equatable, Sendable {
    public let title: String?
    public let items: [TrackSummary]
    public let currentIndex: Int?
    public let continuation: String?
    public let automixPlaylistId: String?
    public let automixParams: String?
}

public enum InnerTubeParsers {
    public static func parseCodecs(from mimeType: String) -> String {
        PlayerScriptRegex.firstCapture(in: mimeType, pattern: #"codecs="([^"]+)""#) ?? ""
    }

    public static func parsePlayerResponse(data: Data) throws -> InnerTubePlayerPayload {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw InnerTubeError.invalidResponse("Expected JSON object")
        }

        let playability = root["playabilityStatus"] as? [String: Any]
        let status = playability?["status"] as? String ?? "UNKNOWN"
        let reason = playability?["reason"] as? String

        let videoDetails = root["videoDetails"] as? [String: Any]
        let videoId = videoDetails?["videoId"] as? String ?? ""
        let title = videoDetails?["title"] as? String ?? ""
        let author = videoDetails?["author"] as? String ?? ""
        let lengthStr = videoDetails?["lengthSeconds"] as? String ?? "0"
        let duration = TimeInterval(lengthStr) ?? 0
        let artworkURL = extractBestThumbnailURL(from: videoDetails?["thumbnail"] as? [String: Any])

        // Critical: perceptualLoudnessDb lives at playerConfig.audioConfig, NOT in adaptiveFormats.
        let audioConfig = (root["playerConfig"] as? [String: Any])?["audioConfig"] as? [String: Any]
        let loudnessDb = audioConfig?["loudnessDb"] as? Double
        let perceptualLoudnessDb = audioConfig?["perceptualLoudnessDb"] as? Double

        let streamingData = root["streamingData"] as? [String: Any]
        let expiresIn: Int
        if let expInt = streamingData?["expiresInSeconds"] as? Int {
            expiresIn = expInt
        } else if let expStr = streamingData?["expiresInSeconds"] as? String, let parsed = Int(expStr) {
            expiresIn = parsed
        } else {
            expiresIn = 300
        }

        let rawFormats = (streamingData?["adaptiveFormats"] as? [[String: Any]] ?? [])
            + (streamingData?["formats"] as? [[String: Any]] ?? [])

        var formats: [InnerTubeAdaptiveFormat] = []
        for entry in rawFormats {
            // Audio-only check: width == nil && mimeType starts with audio/
            guard entry["width"] == nil else { continue }
            guard let itag = entry["itag"] as? Int,
                  let mimeType = entry["mimeType"] as? String else {
                continue
            }
            let bitrate = entry["bitrate"] as? Int ?? (entry["averageBitrate"] as? Int ?? 0)
            let sampleRate: Int?
            if let srInt = entry["audioSampleRate"] as? Int {
                sampleRate = srInt
            } else if let srStr = entry["audioSampleRate"] as? String {
                sampleRate = Int(srStr)
            } else {
                sampleRate = nil
            }
            let contentLength: Int64?
            if let cl = entry["contentLength"] as? Int64 {
                contentLength = cl
            } else if let clStr = entry["contentLength"] as? String {
                contentLength = Int64(clStr)
            } else {
                contentLength = nil
            }
            let cipher = (entry["signatureCipher"] as? String) ?? (entry["cipher"] as? String)
            formats.append(
                InnerTubeAdaptiveFormat(
                    itag: itag,
                    url: entry["url"] as? String,
                    signatureCipher: cipher,
                    mimeType: mimeType,
                    codecs: parseCodecs(from: mimeType),
                    bitrate: bitrate,
                    sampleRate: sampleRate,
                    audioChannels: entry["audioChannels"] as? Int,
                    contentLength: contentLength,
                    loudnessDb: entry["loudnessDb"] as? Double
                )
            )
        }

        return InnerTubePlayerPayload(
            videoId: videoId,
            title: title,
            author: author,
            durationSeconds: duration,
            artworkURL: artworkURL,
            playabilityStatus: status,
            playabilityReason: reason,
            expiresInSeconds: expiresIn,
            loudnessDb: loudnessDb,
            perceptualLoudnessDb: perceptualLoudnessDb,
            adaptiveFormats: formats
        )
    }

    /// Selects the highest-bitrate audio format, strictly preferring AAC/M4A when `preferAAC == true`.
    public static func selectBestAudioFormat(
        from payload: InnerTubePlayerPayload,
        preferAAC: Bool
    ) -> InnerTubeAdaptiveFormat? {
        let audioFormats = payload.adaptiveFormats.filter { $0.isAudioOnly && ($0.url != nil || $0.signatureCipher != nil) }
        guard !audioFormats.isEmpty else { return nil }

        if preferAAC {
            let aac = audioFormats.filter(\.isAACMP4)
            if let bestAAC = aac.max(by: { $0.bitrate < $1.bitrate }) {
                return bestAAC
            }
        }
        return audioFormats.max(by: { $0.bitrate < $1.bitrate })
    }

    public static func parseSearchResponse(data: Data) throws -> ([TrackSummary], String?) {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw InnerTubeError.invalidResponse("Expected JSON object")
        }
        var items: [TrackSummary] = []
        var continuation: String?

        let sections: [[String: Any]]
        if let tabbed = (((root["contents"] as? [String: Any])?["tabbedSearchResultsRenderer"] as? [String: Any])?["tabs"] as? [[String: Any]])?.first,
           let list = (((tabbed["tabRenderer"] as? [String: Any])?["content"] as? [String: Any])?["sectionListRenderer"] as? [String: Any])?["contents"] as? [[String: Any]] {
            sections = list
        } else if let contShelf = (root["continuationContents"] as? [String: Any])?["musicShelfContinuation"] as? [String: Any] {
            continuation = extractContinuation(from: contShelf)
            let contents = contShelf["contents"] as? [[String: Any]] ?? []
            for entry in contents {
                if let r = entry["musicResponsiveListItemRenderer"] as? [String: Any],
                   let track = parseResponsiveListItem(r) {
                    items.append(track)
                }
            }
            return (items, continuation)
        } else {
            return ([], nil)
        }

        for section in sections {
            if let shelf = section["musicShelfRenderer"] as? [String: Any] {
                if continuation == nil {
                    continuation = extractContinuation(from: shelf)
                }
                for entry in shelf["contents"] as? [[String: Any]] ?? [] {
                    if let r = entry["musicResponsiveListItemRenderer"] as? [String: Any],
                       let track = parseResponsiveListItem(r) {
                        items.append(track)
                    }
                }
            } else if let card = section["musicCardShelfRenderer"] as? [String: Any] {
                if let top = parseCardShelfTopTrack(card) {
                    items.append(top)
                }
                for entry in card["contents"] as? [[String: Any]] ?? [] {
                    if let r = entry["musicResponsiveListItemRenderer"] as? [String: Any],
                       let track = parseResponsiveListItem(r) {
                        items.append(track)
                    }
                }
            }
        }
        return (items, continuation)
    }

    public static func parseHomeBrowseResponse(data: Data) throws -> InnerTubeBrowseResult {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw InnerTubeError.invalidResponse("Expected JSON object")
        }

        let sectionList: [String: Any]?
        if let tabs = (((root["contents"] as? [String: Any])?["singleColumnBrowseResultsRenderer"] as? [String: Any])?["tabs"] as? [[String: Any]]),
           let first = tabs.first {
            sectionList = ((first["tabRenderer"] as? [String: Any])?["content"] as? [String: Any])?["sectionListRenderer"] as? [String: Any]
        } else {
            sectionList = (root["continuationContents"] as? [String: Any])?["sectionListContinuation"] as? [String: Any]
        }

        guard let list = sectionList else {
            return InnerTubeBrowseResult(sections: [], continuation: nil)
        }

        var sections: [InnerTubeHomeSection] = []
        for (idx, content) in (list["contents"] as? [[String: Any]] ?? []).enumerated() {
            if let carousel = (content["musicCarouselShelfRenderer"] as? [String: Any]) ?? (content["musicImmersiveCarouselShelfRenderer"] as? [String: Any]) {
                let header = (carousel["header"] as? [String: Any])?["musicCarouselShelfBasicHeaderRenderer"] as? [String: Any]
                let title = joinRuns((header?["title"] as? [String: Any])?["runs"] as? [[String: Any]]) ?? "Recommended"
                var tracks: [TrackSummary] = []
                for item in carousel["contents"] as? [[String: Any]] ?? [] {
                    if let twoRow = item["musicTwoRowItemRenderer"] as? [String: Any], let track = parseTwoRowItem(twoRow) {
                        tracks.append(track)
                    } else if let row = item["musicResponsiveListItemRenderer"] as? [String: Any], let track = parseResponsiveListItem(row) {
                        tracks.append(track)
                    }
                }
                if !tracks.isEmpty {
                    sections.append(InnerTubeHomeSection(id: "yt_sec_\(idx)_\(title)", title: title, items: tracks))
                }
            } else if let shelf = content["musicShelfRenderer"] as? [String: Any] {
                let title = joinRuns((shelf["title"] as? [String: Any])?["runs"] as? [[String: Any]]) ?? "Quick Picks"
                let tracks = (shelf["contents"] as? [[String: Any]] ?? [])
                    .compactMap { $0["musicResponsiveListItemRenderer"] as? [String: Any] }
                    .compactMap(parseResponsiveListItem)
                if !tracks.isEmpty {
                    sections.append(InnerTubeHomeSection(id: "yt_shelf_\(idx)_\(title)", title: title, items: tracks))
                }
            }
        }
        return InnerTubeBrowseResult(sections: sections, continuation: extractContinuation(from: list))
    }

    public static func parseNextResponse(data: Data) throws -> InnerTubeNextResult {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw InnerTubeError.invalidResponse("Expected JSON object")
        }

        var panel: [String: Any]?
        var queueTitle: String?

        if let contPanel = (root["continuationContents"] as? [String: Any])?["playlistPanelContinuation"] as? [String: Any] {
            panel = contPanel
        } else if let tabs = ((((root["contents"] as? [String: Any])?["singleColumnMusicWatchNextResultsRenderer"] as? [String: Any])?["tabbedRenderer"] as? [String: Any])?["watchNextTabbedResultsRenderer"] as? [String: Any])?["tabs"] as? [[String: Any]],
                  let queue = ((tabs.first?["tabRenderer"] as? [String: Any])?["content"] as? [String: Any])?["musicQueueRenderer"] as? [String: Any] {
            panel = (queue["content"] as? [String: Any])?["playlistPanelRenderer"] as? [String: Any]
            let header = (queue["header"] as? [String: Any])?["musicQueueHeaderRenderer"] as? [String: Any]
            queueTitle = joinRuns((header?["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]])
        }

        guard let playlistPanel = panel else {
            return InnerTubeNextResult(title: queueTitle, items: [], currentIndex: nil, continuation: nil, automixPlaylistId: nil, automixParams: nil)
        }

        var tracks: [TrackSummary] = []
        var currentIndex: Int?
        var automixPlaylistId: String?
        var automixParams: String?

        for entry in playlistPanel["contents"] as? [[String: Any]] ?? [] {
            if let video = entry["playlistPanelVideoRenderer"] as? [String: Any],
               let videoId = video["videoId"] as? String {
                let title = joinRuns((video["title"] as? [String: Any])?["runs"] as? [[String: Any]]) ?? ""
                let bylineRuns = (video["longBylineText"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
                let groups = splitRunsBySeparator(bylineRuns)
                let artist = groups.first.map { oddElements($0).compactMap { $0["text"] as? String }.joined(separator: ", ") } ?? ""
                let album = groups.count > 1 ? (groups[1].first?["text"] as? String) : nil
                let durationText = joinRuns((video["lengthText"] as? [String: Any])?["runs"] as? [[String: Any]]) ?? ""
                let thumb = extractBestThumbnailURL(from: video["thumbnail"] as? [String: Any])
                let explicit = hasExplicitBadge(video["badges"] as? [[String: Any]])
                if (video["selected"] as? Bool) == true {
                    currentIndex = tracks.count
                }
                tracks.append(
                    TrackSummary(
                        id: videoId,
                        title: title,
                        artist: artist,
                        album: album,
                        durationSeconds: parseDurationSeconds(durationText),
                        artworkURL: thumb,
                        isExplicit: explicit,
                        source: .ytMusic
                    )
                )
            } else if let preview = entry["automixPreviewVideoRenderer"] as? [String: Any],
                      let endpoint = ((((preview["content"] as? [String: Any])?["automixPlaylistVideoRenderer"] as? [String: Any])?["navigationEndpoint"] as? [String: Any])?["watchPlaylistEndpoint"] as? [String: Any]) {
                automixPlaylistId = endpoint["playlistId"] as? String
                automixParams = endpoint["params"] as? String
            }
        }

        return InnerTubeNextResult(
            title: queueTitle,
            items: tracks,
            currentIndex: currentIndex,
            continuation: extractContinuation(from: playlistPanel),
            automixPlaylistId: automixPlaylistId,
            automixParams: automixParams
        )
    }

    private static func parseResponsiveListItem(_ renderer: [String: Any]) -> TrackSummary? {
        let playlistItemData = renderer["playlistItemData"] as? [String: Any]
        let nav = renderer["navigationEndpoint"] as? [String: Any]
        let overlayEndpoint = ((((renderer["overlay"] as? [String: Any])?["musicItemThumbnailOverlayRenderer"] as? [String: Any])?["content"] as? [String: Any])?["musicPlayButtonRenderer"] as? [String: Any])?["playNavigationEndpoint"] as? [String: Any]
        let watchEndpoint = (nav?["watchEndpoint"] as? [String: Any]) ?? (overlayEndpoint?["watchEndpoint"] as? [String: Any])
        guard let videoId = (playlistItemData?["videoId"] as? String) ?? (watchEndpoint?["videoId"] as? String),
              !videoId.isEmpty else {
            return nil
        }

        let flexColumns = renderer["flexColumns"] as? [[String: Any]] ?? []
        let titleRuns = flexRuns(at: 0, in: flexColumns)
        let title = joinRuns(titleRuns) ?? ""
        let metaRuns = flexColumns.dropFirst().flatMap { col in
            flexRuns(from: col) ?? []
        }
        let groups = cleanMetadataGroups(splitRunsBySeparator(metaRuns))
        let artist = groups.first.map { oddElements($0).compactMap { $0["text"] as? String }.joined(separator: ", ") } ?? ""
        let album = groups.count > 1 ? groups[1].first?["text"] as? String : nil
        let durationText = groups.reversed().flatMap { $0 }.compactMap { $0["text"] as? String }.first { parseDurationSeconds($0) > 0 } ?? ""
        let thumb = extractThumbnailFromRenderer(renderer["thumbnail"] as? [String: Any])
        let explicit = hasExplicitBadge(renderer["badges"] as? [[String: Any]])

        return TrackSummary(
            id: videoId,
            title: title,
            artist: artist,
            album: album,
            durationSeconds: parseDurationSeconds(durationText),
            artworkURL: thumb,
            isExplicit: explicit,
            source: .ytMusic
        )
    }

    private static func parseCardShelfTopTrack(_ renderer: [String: Any]) -> TrackSummary? {
        guard let videoId = ((renderer["onTap"] as? [String: Any])?["watchEndpoint"] as? [String: Any])?["videoId"] as? String else {
            return nil
        }
        let title = joinRuns((renderer["title"] as? [String: Any])?["runs"] as? [[String: Any]]) ?? ""
        let subtitleRuns = (renderer["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
        let groups = splitRunsBySeparator(subtitleRuns)
        let artist = groups.count > 1 ? oddElements(groups[1]).compactMap { $0["text"] as? String }.joined(separator: ", ") : ""
        let album = groups.count > 2 ? (groups[2].first?["text"] as? String) : nil
        let durationText = groups.last?.first?["text"] as? String ?? ""
        return TrackSummary(
            id: videoId,
            title: title,
            artist: artist,
            album: album,
            durationSeconds: parseDurationSeconds(durationText),
            artworkURL: extractThumbnailFromRenderer(renderer["thumbnail"] as? [String: Any]),
            isExplicit: hasExplicitBadge(renderer["subtitleBadges"] as? [[String: Any]]),
            source: .ytMusic
        )
    }

    private static func parseTwoRowItem(_ renderer: [String: Any]) -> TrackSummary? {
        guard let videoId = ((renderer["navigationEndpoint"] as? [String: Any])?["watchEndpoint"] as? [String: Any])?["videoId"] as? String else {
            return nil
        }
        let title = joinRuns((renderer["title"] as? [String: Any])?["runs"] as? [[String: Any]]) ?? ""
        let subtitleRuns = (renderer["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
        let artists = subtitleRuns.compactMap { run -> String? in
            let browseId = ((run["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any])?["browseId"] as? String
            if let browseId = browseId, browseId.hasPrefix("UC") {
                return run["text"] as? String
            }
            return nil
        }
        let fallbackArtist = joinRuns(subtitleRuns) ?? ""
        let artist = artists.isEmpty ? fallbackArtist : artists.joined(separator: ", ")
        let thumb = extractThumbnailFromRenderer(renderer["thumbnailRenderer"] as? [String: Any])
        return TrackSummary(
            id: videoId,
            title: title,
            artist: artist,
            album: nil,
            durationSeconds: 0,
            artworkURL: thumb,
            isExplicit: hasExplicitBadge(renderer["subtitleBadges"] as? [[String: Any]]),
            source: .ytMusic
        )
    }

    private static func flexRuns(at index: Int, in columns: [[String: Any]]) -> [[String: Any]]? {
        guard columns.indices.contains(index) else { return nil }
        return flexRuns(from: columns[index])
    }

    private static func flexRuns(from column: [String: Any]) -> [[String: Any]]? {
        let renderer = (column["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])
            ?? (column["musicResponsiveListItemFixedColumnRenderer"] as? [String: Any])
        return (renderer?["text"] as? [String: Any])?["runs"] as? [[String: Any]]
    }

    private static func joinRuns(_ runs: [[String: Any]]?) -> String? {
        guard let runs = runs, !runs.isEmpty else { return nil }
        let text = runs.compactMap { $0["text"] as? String }.joined()
        return text.isEmpty ? nil : text
    }

    private static func splitRunsBySeparator(_ runs: [[String: Any]]) -> [[[String: Any]]] {
        var groups: [[[String: Any]]] = []
        var current: [[String: Any]] = []
        for run in runs {
            if (run["text"] as? String) == " • " {
                if !current.isEmpty { groups.append(current) }
                current = []
            } else {
                current.append(run)
            }
        }
        if !current.isEmpty { groups.append(current) }
        return groups
    }

    private static func cleanMetadataGroups(_ groups: [[[String: Any]]]) -> [[[String: Any]]] {
        guard let first = groups.first, let firstRun = first.first else { return groups }
        let text = firstRun["text"] as? String ?? ""
        if firstRun["navigationEndpoint"] != nil || text.contains("&") || text.contains(",") {
            return groups
        }
        return Array(groups.dropFirst())
    }

    private static func oddElements(_ runs: [[String: Any]]) -> [[String: Any]] {
        runs.enumerated().compactMap { $0.offset % 2 == 0 ? $0.element : nil }
    }

    private static func hasExplicitBadge(_ badges: [[String: Any]]?) -> Bool {
        guard let badges = badges else { return false }
        return badges.contains { entry in
            let iconType = (((entry["musicInlineBadgeRenderer"] as? [String: Any])?["icon"] as? [String: Any])?["iconType"] as? String)
            return iconType == "MUSIC_EXPLICIT_BADGE"
        }
    }

    private static func extractThumbnailFromRenderer(_ renderer: [String: Any]?) -> URL? {
        guard let renderer = renderer else { return nil }
        let inner = (renderer["musicThumbnailRenderer"] as? [String: Any])
            ?? (renderer["croppedSquareThumbnailRenderer"] as? [String: Any])
            ?? ((renderer["musicAnimatedThumbnailRenderer"] as? [String: Any])?["backupRenderer"] as? [String: Any])
        return extractBestThumbnailURL(from: inner?["thumbnail"] as? [String: Any])
    }

    private static func extractBestThumbnailURL(from thumbnailObj: [String: Any]?) -> URL? {
        guard let thumbs = thumbnailObj?["thumbnails"] as? [[String: Any]],
              var raw = thumbs.last?["url"] as? String,
              !raw.isEmpty else {
            return nil
        }
        if raw.hasPrefix("//") { raw = "https:\(raw)" }
        return URL(string: raw)
    }

    private static func extractContinuation(from container: [String: Any]) -> String? {
        if let list = container["continuations"] as? [[String: Any]], let first = list.first {
            if let token = (first["nextContinuationData"] as? [String: Any])?["continuation"] as? String {
                return token
            }
            if let token = (first["nextRadioContinuationData"] as? [String: Any])?["continuation"] as? String {
                return token
            }
        }
        if let contents = container["contents"] as? [[String: Any]] {
            for entry in contents {
                if let token = (((entry["continuationItemRenderer"] as? [String: Any])?["continuationEndpoint"] as? [String: Any])?["continuationCommand"] as? [String: Any])?["token"] as? String {
                    return token
                }
            }
        }
        return nil
    }

    public static func parseDurationSeconds(_ text: String) -> TimeInterval {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.range(of: #"^\d+(?::\d{2}){1,2}$"#, options: .regularExpression) != nil else {
            return 0
        }
        let parts = trimmed.split(separator: ":").compactMap { TimeInterval($0) }
        if parts.count == 2 {
            return parts[0] * 60 + parts[1]
        }
        if parts.count == 3 {
            return parts[0] * 3600 + parts[1] * 60 + parts[2]
        }
        return 0
    }
}

private enum PlayerScriptRegex {
    static func firstCapture(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges >= 2,
              let r = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[r])
    }
}
