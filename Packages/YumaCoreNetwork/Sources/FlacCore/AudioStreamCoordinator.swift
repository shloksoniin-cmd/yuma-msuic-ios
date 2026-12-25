import Foundation
import InnerTube
import YumaCore

public enum StreamCoordinatorError: Error, Equatable, Sendable {
    case losslessUnavailable
}

/// Resolves playable streams honoring `PlaybackSource`:
/// - When `.flac`: checks source-scoped cache → races `Monochrome` & `Qobuz` in parallel →
///   automatically falls back to InnerTube **AAC/M4A** unless `losslessOnly == true`.
/// - When `.ytMusic`: resolves InnerTube **AAC/M4A** directly.
public final class AudioStreamCoordinator: @unchecked Sendable {
    private let flacRegistry: FlacStreamRegistry
    private let innerTube: InnerTubeServicing
    private let urlCache: StreamURLCache

    public init(
        flacRegistry: FlacStreamRegistry,
        innerTube: InnerTubeServicing,
        urlCache: StreamURLCache = StreamURLCache()
    ) {
        self.flacRegistry = flacRegistry
        self.innerTube = innerTube
        self.urlCache = urlCache
    }

    public func resolve(
        track: TrackSummary,
        isrc: String? = nil,
        preferredSource: PlaybackSource,
        quality: FlacQuality,
        losslessOnly: Bool = false
    ) async throws -> ResolvedStream {
        if preferredSource == .flac {
            let flacKey = StreamCacheKey.make(mediaId: track.id, source: .flac)
            if let cached = await urlCache.get(key: flacKey) {
                return cached
            }
            if let lossless = await flacRegistry.resolveFirstAvailable(
                title: track.title,
                artist: track.artist,
                isrc: isrc,
                quality: quality
            ) {
                await urlCache.set(lossless, forKey: flacKey, defaultTTL: 30 * 60)
                return lossless
            }
            if losslessOnly {
                throw StreamCoordinatorError.losslessUnavailable
            }
        }

        let ytKey = StreamCacheKey.make(mediaId: track.id, source: .ytMusic)
        if let cached = await urlCache.get(key: ytKey) {
            return cached
        }
        let aacStream = try await innerTube.resolveStream(videoId: track.id, preferAAC: true)
        await urlCache.set(aacStream, forKey: ytKey, defaultTTL: 300)
        return aacStream
    }
}
