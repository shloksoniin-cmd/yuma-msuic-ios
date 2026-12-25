import Foundation

public struct CounterpartSegment: Codable, Equatable, Sendable {
    public let sourceStartMs: Int64
    public let targetStartMs: Int64
    public let durationMs: Int64

    public init(sourceStartMs: Int64, targetStartMs: Int64, durationMs: Int64) {
        self.sourceStartMs = sourceStartMs
        self.targetStartMs = targetStartMs
        self.durationMs = durationMs
    }
}

/// Maps playback position between YouTube Music audio and its Official Music Video counterpart.
public struct CounterpartPositionMap: Codable, Equatable, Sendable {
    public let segments: [CounterpartSegment]

    public init(segments: [CounterpartSegment] = []) {
        self.segments = segments.sorted { $0.sourceStartMs < $1.sourceStartMs }
    }

    public func mapPosition(sourcePositionMs: Int64) -> Int64 {
        guard !segments.isEmpty else { return max(0, sourcePositionMs) }
        for segment in segments {
            let end = segment.sourceStartMs + segment.durationMs
            if sourcePositionMs >= segment.sourceStartMs && sourcePositionMs <= end {
                return max(0, segment.targetStartMs + (sourcePositionMs - segment.sourceStartMs))
            }
        }
        let anchor = segments.last { $0.sourceStartMs <= sourcePositionMs } ?? segments[0]
        return max(0, anchor.targetStartMs + (sourcePositionMs - anchor.sourceStartMs))
    }
}
