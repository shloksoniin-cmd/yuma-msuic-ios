import AVFoundation
import Combine
import Foundation
import YumaCore
import YumaSession

/// Automatically routes multichannel / Dolby Atmos (`E-AC-3` / JOC) tracks through
/// `AVPlayer` with Spatial Audio enabled, completely bypassing the stereo `AVAudioEngine`
/// 10-band EQ & `PeakLimiter` pipeline. Standard stereo tracks route to `AVAudioEngine`.
@MainActor
public final class SpatialPassthroughRouter: ObservableObject {
    @Published public private(set) var activeRoute: PlaybackEngineRoute = .avAudioEngineStereo
    @Published public private(set) var activeSignalBadge: AudioSignalBadge = .lossless
    @Published public private(set) var isSpatialAtmosActive: Bool = false
    @Published public private(set) var lastInspection: AudioFormatInspection?

    /// Passthrough `AVPlayer` used strictly for Dolby Atmos / multichannel tracks.
    public let spatialPlayer = AVPlayer()

    private var activeSecurityScopedURL: URL?

    /// Hook invoked before handing audio off to `AVPlayer` so the dual-deck
    /// `AVAudioEngine` stops cleanly (preventing double audio).
    public var onPauseStereoEngine: (() -> Void)?

    /// Hook invoked when routing a stereo track into the dual-deck `AVAudioEngine`.
    public var onPlayStereoEngine: ((URL, AudioFormatInspection) async -> Void)?

    public init() {}

    public func routeAndPrepare(
        url: URL,
        allowSpatialPassthrough: Bool = true,
        isSecurityScoped: Bool = false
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
        activeSignalBadge = inspection.badge
        isSpatialAtmosActive = inspection.isDolbyAtmos

        switch inspection.route {
        case .avPlayerSpatialPassthrough:
            // Guarantee mutual exclusion: silence stereo AVAudioEngine + EQ.
            onPauseStereoEngine?()
            AudioSessionManager.shared.configurePlaybackSession()

            let item = AVPlayerItem(url: url)
            item.allowedAudioSpatializationFormats = .multichannel
            spatialPlayer.replaceCurrentItem(with: item)
            spatialPlayer.play()

        case .avAudioEngineStereo:
            // Silence and release passthrough AVPlayer before starting stereo engine.
            spatialPlayer.pause()
            spatialPlayer.replaceCurrentItem(with: nil)
            await onPlayStereoEngine?(url, inspection)
        }

        return inspection
    }

    public func stopAll() {
        spatialPlayer.pause()
        spatialPlayer.replaceCurrentItem(with: nil)
        onPauseStereoEngine?()
        releaseSecurityScope()
        isSpatialAtmosActive = false
    }

    private func releaseSecurityScope() {
        activeSecurityScopedURL?.stopAccessingSecurityScopedResource()
        activeSecurityScopedURL = nil
    }

    /// Preview helper for Phase 1 UI verification before Phase 3 engine wiring completes.
    public func setPreviewBadge(_ badge: AudioSignalBadge) {
        activeSignalBadge = badge
        isSpatialAtmosActive = badge == .dolbyAtmos
        activeRoute = badge.isSpatial ? .avPlayerSpatialPassthrough : .avAudioEngineStereo
    }
}
