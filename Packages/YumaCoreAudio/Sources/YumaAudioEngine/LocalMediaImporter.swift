import AVFoundation
import Foundation
import UniformTypeIdentifiers
import YumaCore

public struct ImportedLocalTrack: Equatable, Sendable {
    public let url: URL
    public let track: TrackSummary
    public let artworkData: Data?
    public let inspection: AudioFormatInspection

    public init(url: URL, track: TrackSummary, artworkData: Data?, inspection: AudioFormatInspection) {
        self.url = url
        self.track = track
        self.artworkData = artworkData
        self.inspection = inspection
    }
}

/// Supported content types and metadata importer for local FLAC, ALAC, WAV, MP3, AAC, M4A,
/// and Dolby Atmos (`E-AC-3` / JOC / `AC-4`) files via `UIDocumentPickerViewController` / `.fileImporter`.
public enum LocalMediaImporter {
    public static let allowedExtensions: Set<String> = [
        "flac", "alac", "m4a", "mp3", "aac", "wav", "aiff", "aif", "mp4", "ec3", "ac3", "ac4"
    ]

    public static var supportedContentTypes: [UTType] {
        var types: [UTType] = [.audio, .mp3, .wav, .aiff, .mpeg4Audio, .mpeg4Movie]
        for ext in ["flac", "alac", "ec3", "ac3", "ac4"] {
            if let custom = UTType(filenameExtension: ext) {
                types.append(custom)
            }
        }
        return types
    }

    public static func localLibraryDirectory() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("LocalMedia", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Imports a picked security-scoped URL into `Documents/LocalMedia/` (when `copyToLibrary == true`),
    /// extracts title/artist/album/artwork/duration metadata, and runs `DolbyAtmosDetector`.
    public static func importTrack(
        from sourceURL: URL,
        copyToLibrary: Bool = true,
        allowSpatialPassthrough: Bool = true
    ) async throws -> ImportedLocalTrack {
        let accessing = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let targetURL: URL
        if copyToLibrary {
            let dir = localLibraryDirectory()
            let destination = uniqueDestinationURL(in: dir, for: sourceURL.lastPathComponent)
            if FileManager.default.fileExists(atPath: destination.path) {
                targetURL = destination
            } else {
                try FileManager.default.copyItem(at: sourceURL, to: destination)
                targetURL = destination
            }
        } else {
            targetURL = sourceURL
        }

        let asset = AVURLAsset(url: targetURL)
        let metadata = (try? await asset.load(.commonMetadata)) ?? []
        let duration = (try? await asset.load(.duration)).map { $0.isNumeric ? max(0, $0.seconds) : 0 } ?? 0

        var title: String?
        var artist: String?
        var album: String?
        var artworkData: Data?

        for item in metadata {
            guard let commonKey = item.commonKey else { continue }
            switch commonKey {
            case .commonKeyTitle:
                title = try? await item.load(.stringValue)
            case .commonKeyArtist:
                artist = try? await item.load(.stringValue)
            case .commonKeyAlbumName:
                album = try? await item.load(.stringValue)
            case .commonKeyArtwork:
                artworkData = try? await item.load(.dataValue)
            default:
                break
            }
        }

        let fallbackTitle = targetURL.deletingPathExtension().lastPathComponent
        let inspection = await DolbyAtmosDetector.inspect(
            url: targetURL,
            allowSpatialPassthrough: allowSpatialPassthrough
        )
        let trackId = "local:\(YumaCrypto.sha256Hex(targetURL.lastPathComponent).prefix(16))"
        let track = TrackSummary(
            id: trackId,
            title: (title?.isEmpty == false ? title : fallbackTitle) ?? fallbackTitle,
            artist: (artist?.isEmpty == false ? artist : "Local Artist") ?? "Local Artist",
            album: album,
            durationSeconds: duration,
            artworkURL: nil,
            isExplicit: false,
            source: .local
        )
        return ImportedLocalTrack(url: targetURL, track: track, artworkData: artworkData, inspection: inspection)
    }

    private static func uniqueDestinationURL(in directory: URL, for fileName: String) -> URL {
        let base = directory.appendingPathComponent(fileName)
        if !FileManager.default.fileExists(atPath: base.path) {
            return base
        }
        let stem = base.deletingPathExtension().lastPathComponent
        let ext = base.pathExtension
        var index = 1
        while index < 1000 {
            let candidateName = ext.isEmpty ? "\(stem)_\(index)" : "\(stem)_\(index).\(ext)"
            let candidate = directory.appendingPathComponent(candidateName)
            if !FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            index += 1
        }
        return base
    }
}
