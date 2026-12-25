import Foundation

public enum EQConstants {
    public static let standardFrequenciesHz: [Float] = [
        31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000
    ]
    public static let minGainDb: Float = -12.0
    public static let maxGainDb: Float = 12.0
    public static let defaultQ: Float = 1.41
    public static let parameterFadeSeconds: Double = 0.03

    /// Converts RBJ filter Q factor to `AVAudioUnitEQFilterParameters.bandwidth` (octaves).
    public static func bandwidthOctaves(fromQ q: Float = defaultQ) -> Float {
        let clampedQ = max(0.05, min(30.0, q))
        let ln2 = Float(log(2.0))
        return (2.0 / ln2) * asinh(1.0 / (2.0 * clampedQ))
    }

    public static func clampedGain(_ db: Float) -> Float {
        guard db.isFinite else { return 0 }
        return max(minGainDb, min(maxGainDb, db))
    }
}

public struct EQPreset: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let preampDb: Float
    public let bandGainsDb: [Float]
    public let isCustom: Bool

    public init(id: String, name: String, preampDb: Float, bandGainsDb: [Float], isCustom: Bool = false) {
        self.id = id
        self.name = name
        self.preampDb = EQConstants.clampedGain(preampDb)
        let targetCount = EQConstants.standardFrequenciesHz.count
        if bandGainsDb.count == targetCount {
            self.bandGainsDb = bandGainsDb.map(EQConstants.clampedGain)
        } else {
            var padded = Array(repeating: Float(0), count: targetCount)
            for idx in 0..<min(targetCount, bandGainsDb.count) {
                padded[idx] = EQConstants.clampedGain(bandGainsDb[idx])
            }
            self.bandGainsDb = padded
        }
        self.isCustom = isCustom
    }

    public static func custom(name: String, preampDb: Float = 0, bandGainsDb: [Float]) -> EQPreset {
        EQPreset(id: "custom_\(UUID().uuidString)", name: name, preampDb: preampDb, bandGainsDb: bandGainsDb, isCustom: true)
    }

    public static let flat = EQPreset(id: "flat", name: "Flat", preampDb: 0, bandGainsDb: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0])

    public static let builtInPresets: [EQPreset] = [
        flat,
        EQPreset(id: "bass_boost", name: "Bass Boost", preampDb: -2, bandGainsDb: [5.5, 4.8, 3.5, 1.5, 0, 0, 0, 0, 0, 0]),
        EQPreset(id: "vocal", name: "Vocal", preampDb: 0, bandGainsDb: [-1.5, -1, 0, 1.5, 3, 3.5, 2, 0.5, -0.5, -1]),
        EQPreset(id: "treble_boost", name: "Treble Boost", preampDb: -2, bandGainsDb: [0, 0, 0, 0, 0.5, 1.5, 3, 4.5, 5.5, 6]),
        EQPreset(id: "warm", name: "Warm", preampDb: 0, bandGainsDb: [3, 2.5, 2, 1, 0.5, 0, -0.5, -1.5, -2.5, -3]),
        EQPreset(id: "studio", name: "Studio", preampDb: 0, bandGainsDb: [1, 0.5, 0, 0, 0, 0, 0.5, 1, 1.5, 1.5]),
        EQPreset(id: "club", name: "Club", preampDb: -1.5, bandGainsDb: [4.5, 4, 2.5, 0, 0, 0, 1.5, 2.5, 3, 3.5]),
        EQPreset(id: "acoustic", name: "Acoustic", preampDb: -1, bandGainsDb: [3.5, 2.5, 1.5, 0.5, 1, 1.5, 2.5, 3, 2.5, 2])
    ]
}

public struct EQState: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var selectedPresetId: String
    public var preampDb: Float
    public var bandGainsDb: [Float]
    public var customPresets: [EQPreset]

    public init(
        isEnabled: Bool = false,
        selectedPresetId: String = "flat",
        preampDb: Float = 0,
        bandGainsDb: [Float] = EQPreset.flat.bandGainsDb,
        customPresets: [EQPreset] = []
    ) {
        self.isEnabled = isEnabled
        self.selectedPresetId = selectedPresetId
        self.preampDb = EQConstants.clampedGain(preampDb)
        self.bandGainsDb = bandGainsDb.count == EQConstants.standardFrequenciesHz.count
            ? bandGainsDb.map(EQConstants.clampedGain)
            : EQPreset.flat.bandGainsDb
        self.customPresets = customPresets
    }

    public mutating func apply(_ preset: EQPreset) {
        selectedPresetId = preset.id
        preampDb = preset.preampDb
        bandGainsDb = preset.bandGainsDb
    }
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
        guard let db = db, db.isFinite else { return 1.0 }
        let raw = Float(pow(10.0, -db / 20.0))
        return min(max(raw, minGain), maxGain)
    }
}
