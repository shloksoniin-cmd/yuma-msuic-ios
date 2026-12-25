import Foundation
import YumaCore

public enum FlacProviderID: String, Codable, CaseIterable, Sendable {
    case monochrome
    case qobuz = "qbdlx"
}

public enum FlacEndpoints {
    public static let defaultMonochromeStreamer = "https://tracks.monochrome.st"
    public static let monochromeSessionAPI = "https://apiv2.monochrome.st/session"
    public static let monochromeChallengeURL = "https://monochrome.st/challenge"
    public static let qobuzAPIBase = "https://www.qobuz.com/api.json/0.2/"
}

public protocol FlacStreamProvider: Sendable {
    var providerID: FlacProviderID { get }
    func resolve(
        title: String,
        artist: String,
        isrc: String?,
        quality: FlacQuality
    ) async throws -> ResolvedStream?
}

/// Phase 2 implements Monochrome (Streamer/Relay + Turnstile) and Qobuz/QBDLX
/// parallel race resolution with automatic AAC fallback handled in `YumaCoreAudio`.
public final class FlacStreamRegistry: @unchecked Sendable {
    public static let resolveTimeoutSeconds: TimeInterval = 12.0
    private let providers: [FlacStreamProvider]

    public init(providers: [FlacStreamProvider] = []) {
        self.providers = providers
    }

    public func resolveFirstAvailable(
        title: String,
        artist: String,
        isrc: String?,
        quality: FlacQuality
    ) async -> ResolvedStream? {
        for provider in providers {
            if let stream = try? await provider.resolve(
                title: title,
                artist: artist,
                isrc: isrc,
                quality: quality
            ) {
                return stream
            }
        }
        return nil
    }
}
