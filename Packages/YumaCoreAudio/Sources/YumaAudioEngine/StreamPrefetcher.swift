import FlacCore
import Foundation
import Network
import YumaCore

/// N+1 track prefetcher mirroring Android's `StreamPrefetcher.kt`.
/// Writes resolved next-track streams into `Downloads/` while respecting Low Data Mode.
public final class StreamPrefetcher: @unchecked Sendable {
    private let coordinator: AudioStreamCoordinator
    private let diskCache: StreamDiskCacheManager
    private let monitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "re.muwmix.yuma.prefetch.network")
    private var isConstrainedNetwork: Bool = false
    private var activeTask: Task<Void, Never>?

    public init(coordinator: AudioStreamCoordinator, diskCache: StreamDiskCacheManager) {
        self.coordinator = coordinator
        self.diskCache = diskCache
        monitor.pathUpdateHandler = { [weak self] path in
            self?.isConstrainedNetwork = path.isConstrained
        }
        monitor.start(queue: monitorQueue)
    }

    deinit {
        activeTask?.cancel()
        monitor.cancel()
    }

    public func prefetchNext(
        track: TrackSummary?,
        preferredSource: PlaybackSource,
        quality: FlacQuality,
        losslessOnly: Bool
    ) {
        activeTask?.cancel()
        guard let track = track,
              track.source != .local,
              !isConstrainedNetwork else {
            return
        }

        let coordinator = self.coordinator
        let diskCache = self.diskCache
        activeTask = Task.detached(priority: .utility) {
            if Task.isCancelled { return }
            if await diskCache.cachedFileURL(mediaId: track.id, source: preferredSource) != nil {
                return
            }
            guard let resolved = try? await coordinator.resolve(
                track: track,
                preferredSource: preferredSource,
                quality: quality,
                losslessOnly: losslessOnly
            ), !Task.isCancelled else {
                return
            }
            _ = try? await diskCache.fetchAndCache(mediaId: track.id, stream: resolved, bucket: .downloads)
        }
    }

    public func cancel() {
        activeTask?.cancel()
        activeTask = nil
    }
}
