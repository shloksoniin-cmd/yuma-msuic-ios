import Foundation
import YumaCore
import YumaTransport

public enum StreamDiskCacheBucket: String, Sendable {
    case streams = "Streams"
    case downloads = "Downloads"
}

public enum StreamDiskCacheError: Error, Equatable, Sendable {
    case downloadFailed(status: Int)
    case corruptFlacHeader
}

/// Manages source-scoped disk caches mirroring Android's `PlayerCache` & `DownloadCache`:
/// - `Streams/`: LRU cache (default 1024 MB) keyed strictly by `stream_v2_<SOURCE>_<id>.<ext>`
/// - `Downloads/`: unbounded offline/prefetch cache excluded from iCloud backups
public actor StreamDiskCacheManager {
    public let baseDirectory: URL
    public let streamsDirectory: URL
    public let downloadsDirectory: URL
    private let http: HTTPPerforming
    private var maxStreamsBytes: Int64

    public init(
        baseDirectory: URL? = nil,
        maxStreamsMB: Int = 1024,
        http: HTTPPerforming = URLSessionHTTPClient()
    ) {
        let root = baseDirectory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Yuma", isDirectory: true)
        self.baseDirectory = root
        self.streamsDirectory = root.appendingPathComponent(StreamDiskCacheBucket.streams.rawValue, isDirectory: true)
        self.downloadsDirectory = root.appendingPathComponent(StreamDiskCacheBucket.downloads.rawValue, isDirectory: true)
        self.http = http
        self.maxStreamsBytes = maxStreamsMB < 0 ? Int64.max : Int64(maxStreamsMB) * 1024 * 1024

        try? FileManager.default.createDirectory(at: streamsDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: downloadsDirectory, withIntermediateDirectories: true)
        Self.excludeFromBackup(downloadsDirectory)
    }

    public func setMaxStreamsMB(_ mb: Int) {
        maxStreamsBytes = mb < 0 ? Int64.max : Int64(mb) * 1024 * 1024
        pruneStreamsIfNeeded()
    }

    public func cachedFileURL(mediaId: String, source: PlaybackSource) -> URL? {
        for ext in Self.candidateExtensions(for: source) {
            let name = "\(StreamCacheKey.make(mediaId: mediaId, source: source)).\(ext)"
            let dl = downloadsDirectory.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: dl.path) {
                return dl
            }
            let st = streamsDirectory.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: st.path) {
                touch(url: st)
                return st
            }
        }
        return nil
    }

    public func fetchAndCache(
        mediaId: String,
        stream: ResolvedStream,
        bucket: StreamDiskCacheBucket = .streams
    ) async throws -> URL {
        if let existing = cachedFileURL(mediaId: mediaId, source: stream.source) {
            return existing
        }

        let ext = Self.fileExtension(for: stream)
        let fileName = "\(StreamCacheKey.make(mediaId: mediaId, source: stream.source)).\(ext)"
        let targetDir = bucket == .downloads ? downloadsDirectory : streamsDirectory
        let destination = targetDir.appendingPathComponent(fileName)
        let partFile = targetDir.appendingPathComponent("\(fileName).part")

        var request = URLRequest(url: stream.url)
        for (header, value) in stream.headers {
            request.setValue(value, forHTTPHeaderField: header)
        }
        let headerNames = stream.headers.keys.sorted().joined(separator: ",")
        let host = stream.url.host ?? "unknown-host"
        let (data, response) = try await http.data(for: request)
        guard (200..<300).contains(response.statusCode) else {
            print("[StreamDiskCache] HTTP \(response.statusCode) downloading \(mediaId) origin=\(stream.origin) host=\(host) headers=[\(headerNames)]")
            throw StreamDiskCacheError.downloadFailed(status: response.statusCode)
        }
        if ext == "flac" && !FlacHeaderParser.isValidFlacMagic(data) {
            throw StreamDiskCacheError.corruptFlacHeader
        }

        try? FileManager.default.removeItem(at: partFile)
        try data.write(to: partFile, options: .atomic)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: partFile, to: destination)

        if bucket == .downloads {
            Self.excludeFromBackup(destination)
        } else {
            pruneStreamsIfNeeded()
        }
        return destination
    }

    public func evict(mediaId: String) {
        for source in [PlaybackSource.ytMusic, PlaybackSource.flac] {
            for ext in Self.candidateExtensions(for: source) {
                let name = "\(StreamCacheKey.make(mediaId: mediaId, source: source)).\(ext)"
                try? FileManager.default.removeItem(at: streamsDirectory.appendingPathComponent(name))
                try? FileManager.default.removeItem(at: downloadsDirectory.appendingPathComponent(name))
            }
        }
    }

    public func pruneStreamsIfNeeded() {
        guard maxStreamsBytes < Int64.max else { return }
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        guard let urls = try? fm.contentsOfDirectory(at: streamsDirectory, includingPropertiesForKeys: keys) else { return }

        var files: [(url: URL, size: Int64, modified: Date)] = []
        var totalSize: Int64 = 0
        for url in urls where url.pathExtension != "part" {
            guard let vals = try? url.resourceValues(forKeys: Set(keys)),
                  vals.isRegularFile == true else { continue }
            let size = Int64(vals.fileSize ?? 0)
            let modified = vals.contentModificationDate ?? .distantPast
            files.append((url, size, modified))
            totalSize += size
        }

        guard totalSize > maxStreamsBytes else { return }
        for item in files.sorted(by: { $0.modified < $1.modified }) {
            try? fm.removeItem(at: item.url)
            totalSize -= item.size
            if totalSize <= maxStreamsBytes { break }
        }
    }

    public static func fileExtension(for stream: ResolvedStream) -> String {
        let mime = stream.mimeType.lowercased()
        if stream.source == .flac || mime.contains("flac") { return "flac" }
        if mime.contains("wav") { return "wav" }
        if mime.contains("mpeg") { return "mp3" }
        if mime.contains("mp4") || mime.contains("aac") { return "m4a" }
        return "m4a"
    }

    private static func candidateExtensions(for source: PlaybackSource) -> [String] {
        switch source {
        case .flac: return ["flac", "wav"]
        case .ytMusic: return ["m4a", "mp3"]
        case .local: return []
        }
    }

    private func touch(url: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
    }

    private static func excludeFromBackup(_ url: URL) {
        var mutable = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutable.setResourceValues(values)
    }
}
