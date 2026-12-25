import Combine
import FlacCore
import Foundation
import InnerTube
import SpotifyCore
import SwiftData
import YumaAudioDSP
import YumaAudioEngine
import YumaCipher
import YumaCore
import YumaKeychain
import YumaPersistence
import YumaPreferences

/// Composition container wiring network, persistence, Keychain, and dual-path audio engine.
/// Never calls `@MainActor` initializers inside default parameter values (Swift 5.10 / Xcode 16 safe).
@MainActor
public final class AppContainer: ObservableObject {
    public let preferences: AppPreferences
    public let vault: KeychainCredentialVault
    public let innerTube: InnerTubeService
    public let spotifyDiscovery: SpotifyDiscoveryService
    public let flacRegistry: FlacStreamRegistry
    public let streamCoordinator: AudioStreamCoordinator
    public let playback: PlaybackController

    private var cancellables = Set<AnyCancellable>()

    public init(preferences: AppPreferences? = nil) {
        let resolvedPrefs = preferences ?? AppPreferences.shared
        self.preferences = resolvedPrefs
        self.vault = KeychainCredentialVault()

        let authStore = AuthSessionStore(backingStore: vault)
        let cipher = JSCoreCipherEngine()
        let yt = InnerTubeService(authStore: authStore, cipherEngine: cipher)
        self.innerTube = yt

        let spAuth = SpotifyAuthManager(store: vault)
        self.spotifyDiscovery = SpotifyDiscoveryService(authManager: spAuth, innerTube: yt)

        let mono = MonochromeStreamProvider(sessionStore: vault)
        let qobuz = QobuzStreamProvider(credentialProvider: vault)
        let registry = FlacStreamRegistry(providers: [mono, qobuz])
        self.flacRegistry = registry

        let coordinator = AudioStreamCoordinator(flacRegistry: registry, innerTube: yt)
        self.streamCoordinator = coordinator

        let cache = StreamDiskCacheManager(maxStreamsMB: resolvedPrefs.maxSongCacheMB)
        let controller = PlaybackController(
            stereoEngine: StereoAudioEngine(),
            spatialRouter: SpatialPassthroughRouter(),
            diskCache: cache,
            streamCoordinator: coordinator
        )
        controller.preferredSource = resolvedPrefs.playbackSource
        controller.flacQuality = resolvedPrefs.flacQuality
        controller.losslessOnly = resolvedPrefs.losslessOnly
        controller.allowSpatialPassthrough = resolvedPrefs.spatialAtmosPassthrough
        controller.stereoEngine.setNormalization(enabled: resolvedPrefs.audioNormalization)
        self.playback = controller

        bindPreferences()
    }

    private func bindPreferences() {
        preferences.$playbackSource
            .sink { [weak self] value in self?.playback.preferredSource = value }
            .store(in: &cancellables)
        preferences.$flacQuality
            .sink { [weak self] value in self?.playback.flacQuality = value }
            .store(in: &cancellables)
        preferences.$losslessOnly
            .sink { [weak self] value in self?.playback.losslessOnly = value }
            .store(in: &cancellables)
        preferences.$spatialAtmosPassthrough
            .sink { [weak self] value in self?.playback.allowSpatialPassthrough = value }
            .store(in: &cancellables)
        preferences.$audioNormalization
            .sink { [weak self] value in self?.playback.stereoEngine.setNormalization(enabled: value) }
            .store(in: &cancellables)
        preferences.$maxSongCacheMB
            .sink { [weak self] mb in
                guard let self = self else { return }
                Task { await self.playback.diskCache.setMaxStreamsMB(mb) }
            }
            .store(in: &cancellables)
    }

    public func playTrack(_ track: TrackSummary, fromQueue queueTracks: [TrackSummary], context: ModelContext) {
        let startIdx = queueTracks.firstIndex(where: { $0.id == track.id }) ?? 0
        recordTrackHistory(track, context: context)
        Task {
            await playback.playQueue(queueTracks, startIndex: startIdx)
        }
    }

    public func recordTrackHistory(_ track: TrackSummary, context: ModelContext) {
        let songs = SongRepository(context: context)
        let history = HistoryAndAnalyticsRepository(context: context)
        let model = SongModel(
            id: track.id,
            title: track.title,
            duration: Int(track.durationSeconds),
            thumbnailUrl: track.artworkURL?.absoluteString,
            albumName: track.album,
            explicit: track.isExplicit,
            isLocal: track.source == .local
        )
        try? songs.upsert(model)
        try? history.recordPlay(songId: track.id, playTimeMs: Int64(track.durationSeconds * 1000))
    }

    public func toggleLike(for track: TrackSummary, context: ModelContext) -> Bool {
        let songs = SongRepository(context: context)
        if let existing = try? songs.song(id: track.id) {
            let next = !existing.liked
            try? songs.setLiked(id: track.id, liked: next, likedYtm: track.source == .ytMusic ? next : nil)
            return next
        }
        let model = SongModel(
            id: track.id,
            title: track.title,
            duration: Int(track.durationSeconds),
            thumbnailUrl: track.artworkURL?.absoluteString,
            albumName: track.album,
            explicit: track.isExplicit,
            liked: true,
            likedDate: Date(),
            isLocal: track.source == .local
        )
        try? songs.upsert(model)
        try? songs.setLiked(id: track.id, liked: true)
        return true
    }

    public func isLiked(trackId: String, context: ModelContext) -> Bool {
        let songs = SongRepository(context: context)
        return (try? songs.song(id: trackId)?.liked) ?? false
    }
}
