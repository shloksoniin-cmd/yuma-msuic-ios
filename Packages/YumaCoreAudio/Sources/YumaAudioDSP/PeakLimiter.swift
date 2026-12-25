import Foundation

/// Deterministic stereo lookahead peak limiter ported from Android's `PeakLimiter.kt`.
/// Prevents digital clipping when boosting bass / preamp EQ bands without introducing NaN.
public final class PeakLimiterDSP {
    public let sampleRate: Double
    public let channelCount: Int
    public let config: PeakLimiterConfig

    private let lookaheadFrames: Int
    private let holdFrames: Int
    private let releaseCoeff: Float
    private let settledEpsilon: Float = 1e-6

    private var delayBuffer: [Float]
    private var writeIndex: Int = 0
    private var currentGain: Float = 1.0
    private var holdCounter: Int = 0

    public init(sampleRate: Double, channelCount: Int = 2, config: PeakLimiterConfig = PeakLimiterConfig()) {
        self.sampleRate = max(8_000, sampleRate)
        self.channelCount = max(1, channelCount)
        self.config = config
        self.lookaheadFrames = max(1, Int(self.sampleRate * config.lookaheadSeconds))
        self.holdFrames = max(0, Int(self.sampleRate * config.holdSeconds))
        let releaseFrames = max(1.0, self.sampleRate * config.releaseSeconds)
        self.releaseCoeff = Float(exp(-1.0 / releaseFrames))
        self.delayBuffer = Array(repeating: 0, count: self.lookaheadFrames * self.channelCount)
    }

    public func reset() {
        for i in 0..<delayBuffer.count { delayBuffer[i] = 0 }
        writeIndex = 0
        currentGain = 1.0
        holdCounter = 0
    }

    /// Processes interleaved float samples in-place.
    public func processInterleaved(_ samples: inout [Float]) {
        let ceiling = Float(max(0.01, config.ceilingLinear))
        let frames = samples.count / channelCount

        for frame in 0..<frames {
            let base = frame * channelCount
            var framePeak: Float = 0
            for ch in 0..<channelCount {
                let sample = samples[base + ch]
                let clean = sample.isFinite ? sample : 0
                samples[base + ch] = clean
                let absVal = abs(clean)
                if absVal > framePeak { framePeak = absVal }
            }

            let targetGain: Float = framePeak > ceiling ? (ceiling / framePeak) : 1.0
            if targetGain < currentGain {
                currentGain = targetGain
                holdCounter = holdFrames
            } else if holdCounter > 0 {
                holdCounter -= 1
            } else {
                currentGain = targetGain + releaseCoeff * (currentGain - targetGain)
                if abs(1.0 - currentGain) < settledEpsilon {
                    currentGain = 1.0
                }
            }

            let delayBase = writeIndex * channelCount
            for ch in 0..<channelCount {
                let delayed = delayBuffer[delayBase + ch]
                delayBuffer[delayBase + ch] = samples[base + ch]
                let out = delayed * currentGain
                samples[base + ch] = max(-ceiling, min(ceiling, out))
            }
            writeIndex = (writeIndex + 1) % lookaheadFrames
        }
    }
}
