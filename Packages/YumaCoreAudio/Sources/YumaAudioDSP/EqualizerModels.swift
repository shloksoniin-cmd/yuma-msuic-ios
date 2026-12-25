import Foundation

public enum EQConstants {
    public static let standardFrequenciesHz: [Float] = [
        31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000
    ]
    public static let minGainDb: Float = -12.0
    public static let maxGainDb: Float = 12.0
    public static let defaultQ: Float = 1.41
    public static let parameterFadeSeconds: Double = 0.03
}

public struct EQPreset: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let preampDb: Float
    public let bandGainsDb: [Float]

    public init(id: String, name: String, preampDb: Float, bandGainsDb: [Float]) {
        self.id = id
        self.name = name
        self.preampDb = preampDb
        self.bandGainsDb = bandGainsDb
    }

    public static let builtInPresets: [EQPreset] = [
        EQPreset(id: "flat", name: "Flat", preampDb: 0, bandGainsDb: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        EQPreset(id: "bass_boost", name: "Bass Boost", preampDb: -2, bandGainsDb: [5.5, 4.8, 3.5, 1.5, 0, 0, 0, 0, 0, 0]),
        EQPreset(id: "vocal", name: "Vocal", preampDb: 0, bandGainsDb: [-1.5, -1, 0, 1.5, 3, 3.5, 2, 0.5, -0.5, -1]),
        EQPreset(id: "treble_boost", name: "Treble Boost", preampDb: -2, bandGainsDb: [0, 0, 0, 0, 0.5, 1.5, 3, 4.5, 5.5, 6]),
        EQPreset(id: "warm", name: "Warm", preampDb: 0, bandGainsDb: [3, 2.5, 2, 1, 0.5, 0, -0.5, -1.5, -2.5, -3]),
        EQPreset(id: "studio", name: "Studio", preampDb: 0, bandGainsDb: [1, 0.5, 0, 0, 0, 0, 0.5, 1, 1.5, 1.5]),
        EQPreset(id: "club", name: "Club", preampDb: -1.5, bandGainsDb: [4.5, 4, 2.5, 0, 0, 0, 1.5, 2.5, 3, 3.5]),
        EQPreset(id: "acoustic", name: "Acoustic", preampDb: -1, bandGainsDb: [3.5, 2.5, 1.5, 0.5, 1, 1.5, 2.5, 3, 2.5, 2])
    ]
}

/// Constants matching Android's `PeakLimiter.kt`.
public struct PeakLimiterConfig: Codable, Equatable, Sendable {
    public var lookaheadSeconds: Double = 0.005
    public var holdSeconds: Double = 0.025
    public var releaseSeconds: Double = 0.150
    public var ceilingLinear: Double = 1.0

    public init(
        lookaheadSeconds: Double = 0.005,
        holdSeconds: Double = 0.025,
        releaseSeconds: Double = 0.150,
        ceilingLinear: Double = 1.0
    ) {
        self.lookaheadSeconds = lookaheadSeconds
        self.holdSeconds = holdSeconds
        self.releaseSeconds = releaseSeconds
        self.ceilingLinear = ceilingLinear
    }
}

public enum NormalizationMath {
    public static let minGain: Float = 0.25
    public static let maxGain: Float = 1.414

    public static func linearGain(fromPerceptualLoudnessDb db: Double?) -> Float {
        guard let db = db else { return 1.0 }
        let raw = Float(pow(10.0, -db / 20.0))
        return min(max(raw, minGain), maxGain)
    }
}
