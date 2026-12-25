import Foundation

public enum CrossfadeAggressiveness: String, Codable, CaseIterable, Sendable {
    case soft
    case standard
    case club

    public var boundsSeconds: (min: Double, max: Double) {
        switch self {
        case .soft: return (6.0, 14.0)
        case .standard: return (4.0, 20.0)
        case .club: return (3.0, 8.0)
        }
    }

    public var enablesBassSwap: Bool {
        self != .soft
    }
}

/// Pure DSP crossfade & automix curve math ported from Android's `MusicServiceCrossfadeMath.kt`.
public enum CrossfadeMath {
    public static let minFadeMs: Int = 500
    public static let defaultFadeMs: Int = 2000
    public static let clampMinMs: Int = 1000
    public static let clampMaxMs: Int = 20_000
    public static let diveStart: Float = 0.05
    public static let diveSubmerged: Float = 0.35
    public static let diveHoldUntil: Float = 0.45
    public static let incomingStart: Float = 0.30
    public static let bassSwapStart: Float = 0.45
    public static let bassSwapEnd: Float = 0.55
    public static let filterOpenHz: Double = 20_000.0
    public static let filterUnderwaterHz: Double = 2_200.0
    public static let filterFloorHz: Double = 1_000.0

    public static func smoothStep(_ t: Float) -> Float {
        let x = max(0, min(1, t))
        return x * x * (3.0 - 2.0 * x)
    }

    /// Equal-power incoming ramp: `sin(p * π/2)`.
    public static func equalPowerRise(_ progress: Float) -> Float {
        let p = max(0, min(1, progress))
        return sin(p * (.pi / 2.0))
    }

    /// Equal-power outgoing ramp: `cos(p * π/2)`.
    public static func equalPowerFall(_ progress: Float) -> Float {
        let p = max(0, min(1, progress))
        return cos(p * (.pi / 2.0))
    }

    public static func outgoingStageGain(_ progress: Float) -> Float {
        let p = max(0, min(1, progress))
        if p <= diveHoldUntil { return 1.0 }
        return 1.0 - smoothStep((p - diveHoldUntil) / (1.0 - diveHoldUntil))
    }

    public static func incomingStageGain(_ progress: Float) -> Float {
        let p = max(0, min(1, progress))
        if p < incomingStart { return 0.0 }
        return smoothStep((p - incomingStart) / (1.0 - incomingStart))
    }

    public static func outgoingLowPassHz(_ progress: Float) -> Double {
        let p = max(0, min(1, progress))
        if p <= diveStart { return filterOpenHz }
        if p <= diveSubmerged {
            let t = Double(smoothStep((p - diveStart) / (diveSubmerged - diveStart)))
            return filterOpenHz + (filterUnderwaterHz - filterOpenHz) * t
        }
        if p <= diveHoldUntil { return filterUnderwaterHz }
        let t = Double(smoothStep((p - diveHoldUntil) / (1.0 - diveHoldUntil)))
        return filterUnderwaterHz + (filterFloorHz - filterUnderwaterHz) * t
    }

    public static func bassSwapIncomingLinear(_ progress: Float) -> Double {
        let p = max(0, min(1, progress))
        if p <= bassSwapStart { return 0.0 }
        if p >= bassSwapEnd { return 1.0 }
        let mid = (bassSwapStart + bassSwapEnd) * 0.5
        if p < mid {
            return 0.55 * Double((p - bassSwapStart) / (mid - bassSwapStart))
        }
        return 0.55 + 0.45 * Double((p - mid) / (bassSwapEnd - mid))
    }
}
