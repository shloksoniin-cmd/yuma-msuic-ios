import AVFoundation
import Combine
import Foundation
import YumaCore
import YumaSession

/// Automatically routes multichannel / Dolby Atmos (`E-AC-3` / JOC / `AC-4`) tracks through
/// `AVPlayer` with Spatial Audio enabled, completely bypassing the stereo `AVAudioEngine`
/// 10-band EQ & `PeakLimiter` pipeline. Standard stereo tracks route to `StereoAudioEngine`.
@MainActor
public final class SpatialPassthroughRouter: ObservableObject {
    @Published public private(set) var activeRoute: PlaybackEngineRoute = .avAudioEngineStereo
    @Published public private(set) var activeSignalBadge: AudioSignalBadge = .lossless
    @Published public private(set) var isSpatialAtmosActive: Bool = false
    @Published public private(set) var isSpatialPlaying: Bool = false
    @Published public private(set) var spatialCurrentTime: TimeInterval = 0
    @Published public private(set) var spatialDuration: TimeInterval = 0
    @Published public private(set) var lastInspection: AudioFormatInspection?

    /// Passthrough `AVPlayer` used strictly for Dolby Atmos / multichannel tracks.
    public let spatialPlayer = AVPlayer()

    private var activeSecurityScopedURL: URL?
    private var timeObserverToken: Any?
    private var endObserver: NSObjectProtocol?

    /// Hook invoked before handing audio off to `AVPlayer` so the dual-deck
    /// `AVAudioEngine` stops cleanly (preventing double audio).
    public var onPauseStereoEngine: (() -> Void)?

    /// Hook invoked when routing a stereo track into the dual-deck `AVAudioEngine`.
    public var onPlayStereoEngine: ((URL, AudioFormatInspection) async -> Void)?

    /// Hook invoked when an Atmos / multichannel `AVPlayerItem` finishes playing.
    public var onSpatialTrackEnded: (() -> Void)?

    public init() {
        attachTimeObserver()
    }

    deinit {
        if let token = timeObserverToken {
            spatialPlayer.removeTimeObserver(token)
        }
        if let observer = endObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    public func routeAndPrepare(
        url: URL,
        allowSpatialPassthrough: Bool = true,
        isSecurityScoped: Bool = false,
        streamHint: ResolvedStream? = nil
    ) async -> AudioFormatInspection {
        releaseSecurityScope()
        if isSecurityScoped, url.startAccessingSecurityScopedResource() {
            activeSecurityScopedURL = url
        }

        let inspection = await DolbyAtmosDetector.inspect(
            url: url,
            allowSpatialPassthrough: allowSpatialPassthrough
        )
        lastInspection = inspection
        activeRoute = inspection.route
        activeSignalBadge = Self.resolveDisplayBadge(inspection: inspection, streamHint: streamHint)
        isSpatialAtmosActive = inspection.isDolbyAtmos

        switch inspection.route {
        case .avPlayerSpatialPassthrough:
            // Guarantee mutual exclusion: silence stereo AVAudioEngine + EQ.
            onPauseStereoEngine?()
            AudioSessionManager.shared.configurePlaybackSession()

            clearEndObserver()
            let item = AVPlayerItem(url: url)
            item.allowedAudioSpatializationFormats = .multichannel
            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.isSpatialPlaying = false
                    self?.onSpatialTrackEnded?()
                }
            }
            spatialDuration = 0
            spatialCurrentTime = 0
            spatialPlayer.replaceCurrentItem(with: item)
            spatialPlayer.play()
            isSpatialPlaying = true

            if let loadedDuration = try? await item.asset.load(.duration), loadedDuration.isNumeric {
                spatialDuration = max(0, loadedDuration.seconds)
            }

        case .avAudioEngineStereo:
            stopSpatialPlayerOnly()
            await onPlayStereoEngine?(url, inspection)
        }

        return inspection
    }

    public func pauseSpatial() {
        spatialPlayer.pause()
        isSpatialPlaying = false
    }

    public func resumeSpatial() {
        guard activeRoute == .avPlayerSpatialPassthrough, spatialPlayer.currentItem != nil else { return }
        onPauseStereoEngine?()
        spatialPlayer.play()
        isSpatialPlaying = true
    }

    public func seekSpatial(to seconds: TimeInterval) {
        let clamped = max(0, seconds)
        spatialCurrentTime = clamped
        let cm = CMTime(seconds: clamped, preferredTimescale: 600)
        spatialPlayer.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    public func setSpatialRate(_ rate: Float) {
        guard activeRoute == .avPlayerSpatialPassthrough else { return }
        spatialPlayer.rate = max(0.5, min(2.0, rate))
    }

    public func stopAll() {
        stopSpatialPlayerOnly()
        onPauseStereoEngine?()
        releaseSecurityScope()
        isSpatialAtmosActive = false
    }

    public func setPreviewBadge(_ badge: AudioSignalBadge) {
        activeSignalBadge = badge
        isSpatialAtmosActive = badge == .dolbyAtmos
        activeRoute = badge.isSpatial ? .avPlayerSpatialPassthrough : .avAudioEngineStereo
    }

    public static func resolveDisplayBadge(inspection: AudioFormatInspection, streamHint: ResolvedStream?) -> AudioSignalBadge {
        if inspection.badge.isSpatial {
            return inspection.badge
        }
        if let hint = streamHint {
            if hint.source == .flac || hint.mimeType.lowercased().contains("flac") {
                let hiRes = (hint.sampleRate ?? 44_100) > 48_000 || (hint.bitsPerSample ?? 16) > 16
                return hiRes ? .hiResLossless : .lossless
            }
            if hint.mimeType.lowercased().contains("audio/mp4") || hint.mimeType.lowercased().contains("aac") {
                return .aac
            }
        }
        return inspection.badge
    }

    private func stopSpatialPlayerOnly() {
        clearEndObserver()
        spatialPlayer.pause()
        spatialPlayer.replaceCurrentItem(with: nil)
        isSpatialPlaying = false
        spatialCurrentTime = 0
        spatialDuration = 0
    }

    private func clearEndObserver() {
        if let observer = endObserver {
            NotificationCenter.default.removeObserver(observer)
            endObserver = nil
        }
    }

    private func releaseSecurityScope() {
        activeSecurityScopedURL?.stopAccessingSecurityScopedResource()
        activeSecurityScopedURL = nil
    }

    private func attachTimeObserver() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserverToken = spatialPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self = self, self.activeRoute == .avPlayerSpatialPassthrough, time.isNumeric else { return }
                self.spatialCurrentTime = max(0, time.seconds)
                if let dur = self.spatialPlayer.currentItem?.duration, dur.isNumeric {
                    self.spatialDuration = max(0, dur.seconds)
                }
            }
        }
    }
}
