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

/// Parallel priority race across lossless FLAC providers (`Monochrome`, `Qobuz`) with
/// a 12-second timeout and deterministic priority ordering.
public final class FlacStreamRegistry: @unchecked Sendable {
    public static let resolveTimeoutSeconds: TimeInterval = 12.0
    private let providers: [FlacStreamProvider]
    private let timeoutSeconds: TimeInterval

    public init(providers: [FlacStreamProvider] = [], timeoutSeconds: TimeInterval = FlacStreamRegistry.resolveTimeoutSeconds) {
        self.providers = providers
        self.timeoutSeconds = timeoutSeconds
    }

    public func resolveFirstAvailable(
        title: String,
        artist: String,
        isrc: String?,
        quality: FlacQuality
    ) async -> ResolvedStream? {
        guard !providers.isEmpty else { return nil }
        let ordered = providers
        let deadline = timeoutSeconds

        return await withTaskGroup(of: (Int, ResolvedStream?).self) { group in
            for (index, provider) in ordered.enumerated() {
                group.addTask {
                    let stream = try? await provider.resolve(
                        title: title,
                        artist: artist,
                        isrc: isrc,
                        quality: quality
                    )
                    return (index, stream)
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(deadline * 1_000_000_000))
                return (-1, nil)
            }

            var results: [Int: ResolvedStream?] = [:]
            var nextPriorityIndex = 0
            var timedOut = false

            for await (index, stream) in group {
                if index == -1 {
                    timedOut = true
                    break
                }
                results[index] = stream

                while nextPriorityIndex < ordered.count, let resolved = results[nextPriorityIndex] {
                    if let winner = resolved {
                        group.cancelAll()
                        return winner
                    }
                    nextPriorityIndex += 1
                }
                if nextPriorityIndex >= ordered.count {
                    group.cancelAll()
                    return nil
                }
            }

            group.cancelAll()
            if timedOut {
                for idx in 0..<ordered.count {
                    if let resolved = results[idx], let winner = resolved {
                        return winner
                    }
                }
            }
            return nil
        }
    }
}
