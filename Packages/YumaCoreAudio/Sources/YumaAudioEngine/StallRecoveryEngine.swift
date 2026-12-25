import Foundation
import YumaTransport

public enum StallRecoveryDecision: Equatable, Sendable {
    case retry(evictCache: Bool)
    case skipToNext
    case stop
}

/// Port of Android's `playback/recovery/` stall watchdog & retry budget.
public final class StallRecoveryEngine: @unchecked Sendable {
    public static let stallWindowSeconds: TimeInterval = 3.0
    public static let maxConsecutiveErrors: Int = 5

    private var consecutiveErrors: Int = 0
    private var retriedMediaIds: Set<String> = []

    public init() {}

    public func evaluate(mediaId: String, error: Error) -> StallRecoveryDecision {
        consecutiveErrors += 1
        if consecutiveErrors > Self.maxConsecutiveErrors {
            return .stop
        }

        if let cacheErr = error as? StreamDiskCacheError, cacheErr == .corruptFlacHeader {
            if !retriedMediaIds.contains(mediaId) {
                retriedMediaIds.insert(mediaId)
                return .retry(evictCache: true)
            }
            return .skipToNext
        }

        if let httpErr = error as? HTTPClientError, case let .httpStatus(code, _, _) = httpErr,
           [403, 404, 410, 416].contains(code) {
            if !retriedMediaIds.contains(mediaId) {
                retriedMediaIds.insert(mediaId)
                return .retry(evictCache: true)
            }
            return .skipToNext
        }

        if error is URLError, !retriedMediaIds.contains(mediaId) {
            retriedMediaIds.insert(mediaId)
            return .retry(evictCache: false)
        }

        return .skipToNext
    }

    public func markRecovered(mediaId: String) {
        consecutiveErrors = 0
        retriedMediaIds.remove(mediaId)
    }

    public func reset() {
        consecutiveErrors = 0
        retriedMediaIds.removeAll()
    }
}
