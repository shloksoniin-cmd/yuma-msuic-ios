import AudioToolbox
import AVFoundation
import Combine
import Foundation
import YumaAudioDSP

/// Dual-deck Hi-Res stereo playback engine using `AVAudioEngine` (Float32 / 24-bit PCM headroom):
///
/// ```
/// Deck A (AVAudioPlayerNode) -> TimePitch -> Mixer A ─┐
///                                                     ├─> MixBus -> 10-Band EQ -> PeakLimiter -> Normalization -> Output
/// Deck B (AVAudioPlayerNode) -> TimePitch -> Mixer B ─┘
/// ```
///
/// Strictly bypassed whenever `SpatialPassthroughRouter` activates Dolby Atmos `AVPlayer` passthrough.
@MainActor
public final class StereoAudioEngine: ObservableObject {
    public enum DeckID: Sendable {
        case deckA
        case deckB

        public var opposite: DeckID { self == .deckA ? .deckB : .deckA }
    }

    @Published public private(set) var isPlaying: Bool = false
    @Published public private(set) var currentTimeSeconds: TimeInterval = 0
    @Published public private(set) var durationSeconds: TimeInterval = 0
    @Published public private(set) var activeDeck: DeckID = .deckA
    @Published public private(set) var eqState: EQState = EQState()
    @Published public private(set) var playbackRate: Float = 1.0
    @Published public private(set) var pitchCents: Float = 0.0
    @Published public private(set) var normalizationEnabled: Bool = true
    @Published public private(set) var isCrossfading: Bool = false

    public var onTrackEnded: (() -> Void)?
    public var onError: ((Error) -> Void)?

    private let engine = AVAudioEngine()
    private let deckA = AVAudioPlayerNode()
    private let deckB = AVAudioPlayerNode()
    private let pitchA = AVAudioUnitTimePitch()
    private let pitchB = AVAudioUnitTimePitch()
    private let mixerA = AVAudioMixerNode()
    private let mixerB = AVAudioMixerNode()
    private let mixBus = AVAudioMixerNode()
    private let eqUnit = AVAudioUnitEQ(numberOfBands: EQConstants.standardFrequenciesHz.count)
    private let limiterNode: AVAudioUnitEffect
    private let normalizationNode = AVAudioMixerNode()

    private var fileA: AVAudioFile?
    private var fileB: AVAudioFile?
    private var seekOffsetFramesA: AVAudioFramePosition = 0
    private var seekOffsetFramesB: AVAudioFramePosition = 0
    private var activeLoudnessGain: Float = 1.0
    private var currentSampleRate: Double = 48_000
    private var isConfigured = false
    private var generationToken: UInt64 = 0
    private var progressTimer: Timer?
    private var crossfadeTask: Task<Void, Never>?

    public init(limiterConfig: PeakLimiterConfig = PeakLimiterConfig()) {
        let desc = AudioComponentDescription(
            componentType: kAudioUnitType_Effect,
            componentSubType: kAudioUnitSubType_PeakLimiter,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        self.limiterNode = AVAudioUnitEffect(audioComponentDescription: desc)
        setupGraph(limiterConfig: limiterConfig)
    }

    private func setupGraph(limiterConfig: PeakLimiterConfig) {
        guard !isConfigured else { return }
        isConfigured = true

        engine.attach(deckA)
        engine.attach(deckB)
        engine.attach(pitchA)
        engine.attach(pitchB)
        engine.attach(mixerA)
        engine.attach(mixerB)
        engine.attach(mixBus)
        engine.attach(eqUnit)
        engine.attach(limiterNode)
        engine.attach(normalizationNode)

        engine.connect(deckA, to: pitchA, format: nil)
        engine.connect(pitchA, to: mixerA, format: nil)
        engine.connect(mixerA, to: mixBus, format: nil)

        engine.connect(deckB, to: pitchB, format: nil)
        engine.connect(pitchB, to: mixerB, format: nil)
        engine.connect(mixerB, to: mixBus, format: nil)

        engine.connect(mixBus, to: eqUnit, format: nil)
        engine.connect(eqUnit, to: limiterNode, format: nil)
        engine.connect(limiterNode, to: normalizationNode, format: nil)
        engine.connect(normalizationNode, to: engine.mainMixerNode, format: nil)

        configureEQBands()
        configureLimiter(limiterConfig)

        mixerA.outputVolume = 1.0
        mixerB.outputVolume = 0.0
        normalizationNode.outputVolume = 1.0
        engine.prepare()
    }

    private func configureEQBands() {
        let bandwidth = EQConstants.bandwidthOctaves(fromQ: EQConstants.defaultQ)
        for (idx, freq) in EQConstants.standardFrequenciesHz.enumerated() {
            let band = eqUnit.bands[idx]
            band.filterType = .parametric
            band.frequency = freq
            band.bandwidth = bandwidth
            band.gain = 0
            band.bypass = true
        }
        eqUnit.globalGain = 0
        eqUnit.bypass = true
    }

    private func configureLimiter(_ config: PeakLimiterConfig) {
        let attack = Float32(max(0.001, min(0.030, config.lookaheadSeconds)))
        let decay = Float32(max(0.001, min(0.060, config.releaseSeconds)))
        AudioUnitSetParameter(limiterNode.audioUnit, kLimiterParam_AttackTime, kAudioUnitScope_Global, 0, attack, 0)
        AudioUnitSetParameter(limiterNode.audioUnit, kLimiterParam_DecayTime, kAudioUnitScope_Global, 0, decay, 0)
        AudioUnitSetParameter(limiterNode.audioUnit, kLimiterParam_PreGain, kAudioUnitScope_Global, 0, 0.0, 0)
    }

    public func applyEQ(_ newState: EQState) {
        eqState = newState
        eqUnit.bypass = !newState.isEnabled
        eqUnit.globalGain = newState.isEnabled ? EQConstants.clampedGain(newState.preampDb) : 0
        for idx in 0..<EQConstants.standardFrequenciesHz.count {
            let gain = idx < newState.bandGainsDb.count ? EQConstants.clampedGain(newState.bandGainsDb[idx]) : 0
            eqUnit.bands[idx].gain = gain
            eqUnit.bands[idx].bypass = !newState.isEnabled
        }
    }

    public func setNormalization(enabled: Bool, perceptualLoudnessDb: Double? = nil) {
        normalizationEnabled = enabled
        if let db = perceptualLoudnessDb {
            activeLoudnessGain = NormalizationMath.linearGain(fromPerceptualLoudnessDb: db)
        }
        normalizationNode.outputVolume = enabled ? activeLoudnessGain : 1.0
    }

    public func setPlaybackRate(_ rate: Float, pitchCents: Float? = nil) {
        let clampedRate = max(0.5, min(2.0, rate))
        playbackRate = clampedRate
        pitchA.rate = clampedRate
        pitchB.rate = clampedRate
        if let pitch = pitchCents {
            let clampedPitch = max(-1200, min(1200, pitch))
            self.pitchCents = clampedPitch
            pitchA.pitch = clampedPitch
            pitchB.pitch = clampedPitch
        }
    }

    public func loadAndPlay(
        fileURL: URL,
        perceptualLoudnessDb: Double? = nil,
        crossfadeDurationMs: Int = 0
    ) throws {
        crossfadeTask?.cancel()
        let file = try AVAudioFile(forReading: fileURL)

        let targetDeck: DeckID = (isPlaying && crossfadeDurationMs >= CrossfadeMath.minFadeMs) ? activeDeck.opposite : activeDeck
        let outgoingDeck = activeDeck
        let node = playerNode(for: targetDeck)
        let pitchNode = pitchNode(for: targetDeck)
        let mixer = mixerNode(for: targetDeck)

        node.stop()
        engine.connect(node, to: pitchNode, format: file.processingFormat)

        setFile(file, for: targetDeck)
        setSeekOffset(0, for: targetDeck)
        currentSampleRate = file.processingFormat.sampleRate
        durationSeconds = currentSampleRate > 0 ? Double(file.length) / currentSampleRate : 0
        currentTimeSeconds = 0

        activeLoudnessGain = NormalizationMath.linearGain(fromPerceptualLoudnessDb: perceptualLoudnessDb)
        normalizationNode.outputVolume = normalizationEnabled ? activeLoudnessGain : 1.0

        try startEngineIfNeeded()

        generationToken &+= 1
        let expectedGen = generationToken
        schedule(file: file, fromFrame: 0, on: node, token: expectedGen)

        if targetDeck != outgoingDeck && crossfadeDurationMs >= CrossfadeMath.minFadeMs {
            mixer.outputVolume = 0
            node.play()
            runEqualPowerCrossfade(outgoing: outgoingDeck, incoming: targetDeck, durationMs: crossfadeDurationMs)
        } else {
            playerNode(for: targetDeck.opposite).stop()
            mixerNode(for: targetDeck.opposite).outputVolume = 0
            mixer.outputVolume = 1.0
            activeDeck = targetDeck
            node.play()
        }

        isPlaying = true
        startProgressTimer()
    }

    public func play() {
        guard currentFile() != nil else { return }
        do {
            try startEngineIfNeeded()
            playerNode(for: activeDeck).play()
            isPlaying = true
            startProgressTimer()
        } catch {
            onError?(error)
        }
    }

    public func pause() {
        playerNode(for: activeDeck).pause()
        if isCrossfading {
            playerNode(for: activeDeck.opposite).pause()
        }
        isPlaying = false
        stopProgressTimer()
    }

    public func stop() {
        crossfadeTask?.cancel()
        isCrossfading = false
        generationToken &+= 1
        deckA.stop()
        deckB.stop()
        mixerA.outputVolume = 1.0
        mixerB.outputVolume = 0.0
        isPlaying = false
        currentTimeSeconds = 0
        stopProgressTimer()
    }

    public func seek(to seconds: TimeInterval) {
        guard let file = currentFile() else { return }
        let sr = file.processingFormat.sampleRate
        guard sr > 0 else { return }
        let clampedSeconds = max(0, min(durationSeconds, seconds))
        let targetFrame = AVAudioFramePosition(clampedSeconds * sr)
        let remaining = max(0, file.length - targetFrame)
        guard remaining > 0 else {
            onTrackEnded?()
            return
        }

        let wasPlaying = isPlaying
        let node = playerNode(for: activeDeck)
        generationToken &+= 1
        let expectedGen = generationToken

        node.stop()
        setSeekOffset(targetFrame, for: activeDeck)
        currentTimeSeconds = clampedSeconds

        schedule(file: file, fromFrame: targetFrame, on: node, token: expectedGen)
        if wasPlaying {
            try? startEngineIfNeeded()
            node.play()
        }
    }

    public func handleAudioRouteOrInterruptionReset() {
        guard !engine.isRunning else { return }
        engine.prepare()
        if isPlaying {
            try? engine.start()
            playerNode(for: activeDeck).play()
        }
    }

    private func startEngineIfNeeded() throws {
        if !engine.isRunning {
            engine.prepare()
            try engine.start()
        }
    }

    private func schedule(file: AVAudioFile, fromFrame startFrame: AVAudioFramePosition, on node: AVAudioPlayerNode, token: UInt64) {
        let frameCount = AVAudioFrameCount(max(0, file.length - startFrame))
        guard frameCount > 0 else { return }
        node.scheduleSegment(file, startingFrame: startFrame, frameCount: frameCount, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self, self.generationToken == token, self.isPlaying else { return }
                self.isPlaying = false
                self.currentTimeSeconds = self.durationSeconds
                self.stopProgressTimer()
                self.onTrackEnded?()
            }
        }
    }

    private func runEqualPowerCrossfade(outgoing: DeckID, incoming: DeckID, durationMs: Int) {
        isCrossfading = true
        let steps = max(1, durationMs / 32)
        let stepNs = UInt64(32_000_000)
        let outMixer = mixerNode(for: outgoing)
        let inMixer = mixerNode(for: incoming)
        let outNode = playerNode(for: outgoing)

        activeDeck = incoming
        crossfadeTask = Task { @MainActor [weak self] in
            for step in 1...steps {
                if Task.isCancelled { return }
                let progress = Float(step) / Float(steps)
                outMixer.outputVolume = CrossfadeMath.equalPowerFall(progress)
                inMixer.outputVolume = CrossfadeMath.equalPowerRise(progress)
                try? await Task.sleep(nanoseconds: stepNs)
            }
            guard let self = self, !Task.isCancelled else { return }
            outNode.stop()
            outMixer.outputVolume = 0
            inMixer.outputVolume = 1.0
            self.isCrossfading = false
        }
    }

    private func startProgressTimer() {
        stopProgressTimer()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshCurrentTime()
            }
        }
    }

    private func stopProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = nil
    }

    private func refreshCurrentTime() {
        guard isPlaying,
              let file = currentFile(),
              let nodeTime = playerNode(for: activeDeck).lastRenderTime,
              let playerTime = playerNode(for: activeDeck).playerTime(forNodeTime: nodeTime) else {
            return
        }
        let sr = file.processingFormat.sampleRate
        guard sr > 0 else { return }
        let frame = seekOffset(for: activeDeck) + playerTime.sampleTime
        currentTimeSeconds = max(0, min(durationSeconds, Double(frame) / sr))
    }

    private func playerNode(for deck: DeckID) -> AVAudioPlayerNode { deck == .deckA ? deckA : deckB }
    private func pitchNode(for deck: DeckID) -> AVAudioUnitTimePitch { deck == .deckA ? pitchA : pitchB }
    private func mixerNode(for deck: DeckID) -> AVAudioMixerNode { deck == .deckA ? mixerA : mixerB }
    private func currentFile() -> AVAudioFile? { activeDeck == .deckA ? fileA : fileB }
    private func setFile(_ file: AVAudioFile?, for deck: DeckID) { if deck == .deckA { fileA = file } else { fileB = file } }
    private func seekOffset(for deck: DeckID) -> AVAudioFramePosition { deck == .deckA ? seekOffsetFramesA : seekOffsetFramesB }
    private func setSeekOffset(_ offset: AVAudioFramePosition, for deck: DeckID) {
        if deck == .deckA { seekOffsetFramesA = offset } else { seekOffsetFramesB = offset }
    }
}
