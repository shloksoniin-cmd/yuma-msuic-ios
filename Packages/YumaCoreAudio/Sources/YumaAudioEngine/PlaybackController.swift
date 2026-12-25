import Combine
import FlacCore
import Foundation
import YumaAudioDSP
import YumaCore
import YumaSession

/// Unified playback coordinator wiring:
/// - `PlaybackQueue` (play next, shuffle, repeat)
/// - `AudioStreamCoordinator` (Monochrome/Qobuz FLAC + AAC fallback)
/// - `StreamDiskCacheManager` (source-scoped `Streams/` & `Downloads/`)
/// - `StreamPrefetcher` (N+1) + `StallRecoveryEngine`
/// - `StereoAudioEngine` (dual-deck `AVAudioEngine` + 10-band EQ + `PeakLimiter` + normalization)
/// - `SpatialPassthroughRouter` (`AVPlayer` Dolby Atmos passthrough)
/// - `AudioSessionManager` (`AVAudioSession`, `MPNowPlayingInfoCenter`, `MPRemoteCommandCenter`)
@MainActor
public final class PlaybackController: ObservableObject {
    @Published public private(set) var queue = PlaybackQueue()
    @Published public private(set) var currentTrack: TrackSummary?
    @Published public private(set) var isPlaying: Bool = false
    @Published public private(set) var isLoading: Bool = false
    @Published public private(set) var currentTimeSeconds: TimeInterval = 0
    @Published public private(set) var durationSeconds: TimeInterval = 0
    @Published public private(set) var activeSignalBadge: AudioSignalBadge = .lossless
    @Published public private(set) var activeRoute: PlaybackEngineRoute = .avAudioEngineStereo
    @Published public private(set) var lastErrorMessage: String?
    @Published public private(set) var sleepTimerRemainingSeconds: Int?

    public let stereoEngine: StereoAudioEngine
    public let spatialRouter: SpatialPassthroughRouter
    public let diskCache: StreamDiskCacheManager
    public var preferredSource: PlaybackSource = .flac
    public var flacQuality: FlacQuality = .hiRes
    public var losslessOnly: Bool = false
    public var allowSpatialPassthrough: Bool = true
    public var crossfadeDurationMs: Int = CrossfadeMath.defaultFadeMs

    private let streamCoordinator: AudioStreamCoordinator?
    private let prefetcher: StreamPrefetcher?
    private let recovery = StallRecoveryEngine()
    private var localURLMap: [String: URL] = [:]
    private var artworkMap: [String: Data] = [:]
    private var cancellables = Set<AnyCancellable>()
    private var sleepTask: Task<Void, Never>?

    public init(
            stereoEngine: StereoAudioEngine? = nil,
            spatialRouter: SpatialPassthroughRouter? = nil,
            diskCache: StreamDiskCacheManager = StreamDiskCacheManager(),
            streamCoordinator: AudioStreamCoordinator? = nil
        ) {
            self.stereoEngine = stereoEngine ?? StereoAudioEngine()
            self.spatialRouter = spatialRouter ?? SpatialPassthroughRouter()
            self.diskCache = diskCache
            self.streamCoordinator = streamCoordinator
            self.prefetcher = streamCoordinator.map { StreamPrefetcher(coordinator: $0, diskCache: diskCache) }

            bindSubsystems()
        }

    private func bindSubsystems() {
        spatialRouter.onPauseStereoEngine = { [weak self] in
            self?.stereoEngine.pause()
        }
        spatialRouter.onSpatialTrackEnded = { [weak self] in
            Task { @MainActor [weak self] in
                await self?.skipNext()
            }
        }
        stereoEngine.onTrackEnded = { [weak self] in
            Task { @MainActor [weak self] in
                await self?.skipNext()
            }
        }

        stereoEngine.$currentTimeSeconds
            .sink { [weak self] value in
                guard let self = self, self.activeRoute == .avAudioEngineStereo else { return }
                self.currentTimeSeconds = value
                self.pushNowPlaying()
            }
            .store(in: &cancellables)

        stereoEngine.$durationSeconds
            .sink { [weak self] value in
                guard let self = self, self.activeRoute == .avAudioEngineStereo else { return }
                self.durationSeconds = value
            }
            .store(in: &cancellables)

        stereoEngine.$isPlaying
            .sink { [weak self] value in
                guard let self = self, self.activeRoute == .avAudioEngineStereo else { return }
                self.isPlaying = value
                self.pushNowPlaying()
            }
            .store(in: &cancellables)

        spatialRouter.$spatialCurrentTime
            .sink { [weak self] value in
                guard let self = self, self.activeRoute == .avPlayerSpatialPassthrough else { return }
                self.currentTimeSeconds = value
                self.pushNowPlaying()
            }
            .store(in: &cancellables)

        spatialRouter.$spatialDuration
            .sink { [weak self] value in
                guard let self = self, self.activeRoute == .avPlayerSpatialPassthrough else { return }
                self.durationSeconds = value
            }
            .store(in: &cancellables)

        spatialRouter.$isSpatialPlaying
            .sink { [weak self] value in
                guard let self = self, self.activeRoute == .avPlayerSpatialPassthrough else { return }
                self.isPlaying = value
                self.pushNowPlaying()
            }
            .store(in: &cancellables)

        spatialRouter.$activeSignalBadge
            .assign(to: &$activeSignalBadge)

        spatialRouter.$activeRoute
            .assign(to: &$activeRoute)

        let session = AudioSessionManager.shared
        session.onInterruptionBegan = { [weak self] in self?.pause() }
        session.onInterruptionEndedShouldResume = { [weak self] shouldResume in
            if shouldResume { self?.resume() }
        }
        session.onRouteBecameUnavailable = { [weak self] in self?.pause() }
        session.onMediaServicesReset = { [weak self] in
            self?.stereoEngine.handleAudioRouteOrInterruptionReset()
        }
        session.registerRemoteCommands(
            RemoteCommandHandlers(
                onPlay: { [weak self] in self?.resume() },
                onPause: { [weak self] in self?.pause() },
                onTogglePlayPause: { [weak self] in self?.togglePlayPause() },
                onNext: { [weak self] in Task { @MainActor [weak self] in await self?.skipNext() } },
                onPrevious: { [weak self] in Task { @MainActor [weak self] in await self?.skipPrevious() } },
                onSeek: { [weak self] time in self?.seek(to: time) }
            )
        )
    }

    public func playQueue(_ tracks: [TrackSummary], startIndex: Int = 0) async {
        queue.setQueue(tracks, startIndex: startIndex)
        guard let active = queue.currentTrack else { return }
        await loadAndPlay(track: active)
    }

    public func playLocal(_ imported: ImportedLocalTrack) async {
        localURLMap[imported.track.id] = imported.url
        if let art = imported.artworkData {
            artworkMap[imported.track.id] = art
        }
        queue.setQueue([imported.track], startIndex: 0)
        await loadAndPlay(track: imported.track)
    }

    public func playNext(_ track: TrackSummary) {
        queue.playNext(track)
        schedulePrefetch()
    }

    public func toggleShuffle() {
        queue.setShuffle(!queue.shuffleEnabled)
        schedulePrefetch()
    }

    public func cycleRepeatMode() {
        queue.repeatMode = queue.repeatMode.next
        schedulePrefetch()
    }

    public func togglePlayPause() {
        isPlaying ? pause() : resume()
    }

    public func pause() {
        if activeRoute == .avPlayerSpatialPassthrough {
            spatialRouter.pauseSpatial()
        } else {
            stereoEngine.pause()
        }
    }

    public func resume() {
        AudioSessionManager.shared.configurePlaybackSession()
        if activeRoute == .avPlayerSpatialPassthrough {
            spatialRouter.resumeSpatial()
        } else {
            stereoEngine.play()
        }
    }

    public func seek(to seconds: TimeInterval) {
        if activeRoute == .avPlayerSpatialPassthrough {
            spatialRouter.seekSpatial(to: seconds)
        } else {
            stereoEngine.seek(to: seconds)
        }
    }

    public func skipNext() async {
        guard let next = queue.advanceToNext() else {
            pause()
            return
        }
        await loadAndPlay(track: next)
    }

    public func skipPrevious() async {
        if currentTimeSeconds > 3.0 {
            seek(to: 0)
            return
        }
        guard let prev = queue.advanceToPrevious() else { return }
        await loadAndPlay(track: prev)
    }

    public func startSleepTimer(minutes: Int) {
        sleepTask?.cancel()
        guard minutes > 0 else {
            sleepTimerRemainingSeconds = nil
            return
        }
        sleepTimerRemainingSeconds = minutes * 60
        sleepTask = Task { @MainActor [weak self] in
            while let self = self, let remaining = self.sleepTimerRemainingSeconds, remaining > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                self.sleepTimerRemainingSeconds = remaining - 1
            }
            guard let self = self, !Task.isCancelled else { return }
            self.sleepTimerRemainingSeconds = nil
            self.pause()
        }
    }

    public func cancelSleepTimer() {
        sleepTask?.cancel()
        sleepTask = nil
        sleepTimerRemainingSeconds = nil
    }

    private func loadAndPlay(track: TrackSummary) async {
        currentTrack = track
        isLoading = true
        lastErrorMessage = nil
        defer { isLoading = false }

        do {
            AudioSessionManager.shared.configurePlaybackSession()
            let fileURL: URL
            var resolvedHint: ResolvedStream?

            if let local = localURLMap[track.id] {
                fileURL = local
            } else if let coordinator = streamCoordinator {
                let resolved = try await coordinator.resolve(
                    track: track,
                    preferredSource: preferredSource,
                    quality: flacQuality,
                    losslessOnly: losslessOnly
                )
                resolvedHint = resolved
                print("[PlaybackController] Resolved track=\(track.id) origin=\(resolved.origin) host=\(resolved.url.host ?? "unknown") mime=\(resolved.mimeType)")
                fileURL = try await diskCache.fetchAndCache(mediaId: track.id, stream: resolved, bucket: .streams)
            } else {
                lastErrorMessage = "No stream coordinator configured for remote track."
                return
            }

            let loudnessDb = resolvedHint?.perceptualLoudnessDb
            spatialRouter.onPlayStereoEngine = { [weak self] url, _ in
                guard let self = self else { return }
                do {
                    try self.stereoEngine.loadAndPlay(
                        fileURL: url,
                        perceptualLoudnessDb: loudnessDb,
                        crossfadeDurationMs: self.crossfadeDurationMs
                    )
                } catch {
                    print("[PlaybackController] Stereo engine error for \(track.id): \(error)")
                    self.lastErrorMessage = error.localizedDescription
                }
            }

            _ = await spatialRouter.routeAndPrepare(
                url: fileURL,
                allowSpatialPassthrough: allowSpatialPassthrough,
                isSecurityScoped: false,
                streamHint: resolvedHint
            )
            recovery.markRecovered(mediaId: track.id)
            pushNowPlaying()
            schedulePrefetch()
        } catch {
            print("[PlaybackController] Failed loadAndPlay for \(track.id): \(error)")
            lastErrorMessage = error.localizedDescription
            switch recovery.evaluate(mediaId: track.id, error: error) {
            case let .retry(evictCache):
                if evictCache { await diskCache.evict(mediaId: track.id) }
                await loadAndPlay(track: track)
            case .skipToNext:
                await skipNext()
            case .stop:
                pause()
            }
        }
    }

    private func schedulePrefetch() {
        prefetcher?.prefetchNext(
            track: queue.peekNextTrack(),
            preferredSource: preferredSource,
            quality: flacQuality,
            losslessOnly: losslessOnly
        )
    }

    private func pushNowPlaying() {
        guard let track = currentTrack else { return }
        AudioSessionManager.shared.updateNowPlaying(
            title: track.title,
            artist: track.artist,
            album: track.album,
            duration: durationSeconds > 0 ? durationSeconds : track.durationSeconds,
            elapsed: currentTimeSeconds,
            rate: isPlaying ? stereoEngine.playbackRate : 0.0,
            artworkData: artworkMap[track.id]
        )
    }
}
