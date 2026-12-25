import AVFoundation
import Foundation
import MediaPlayer
import UIKit

public struct RemoteCommandHandlers {
    public var onPlay: (() -> Void)?
    public var onPause: (() -> Void)?
    public var onTogglePlayPause: (() -> Void)?
    public var onNext: (() -> Void)?
    public var onPrevious: (() -> Void)?
    public var onSeek: ((TimeInterval) -> Void)?

    public init(
        onPlay: (() -> Void)? = nil,
        onPause: (() -> Void)? = nil,
        onTogglePlayPause: (() -> Void)? = nil,
        onNext: (() -> Void)? = nil,
        onPrevious: (() -> Void)? = nil,
        onSeek: ((TimeInterval) -> Void)? = nil
    ) {
        self.onPlay = onPlay
        self.onPause = onPause
        self.onTogglePlayPause = onTogglePlayPause
        self.onNext = onNext
        self.onPrevious = onPrevious
        self.onSeek = onSeek
    }
}

/// Manages `AVAudioSession`, interruption / route-change observers,
/// `MPNowPlayingInfoCenter`, and `MPRemoteCommandCenter`.
public final class AudioSessionManager {
    public static let shared = AudioSessionManager()

    public var onInterruptionBegan: (() -> Void)?
    public var onInterruptionEndedShouldResume: ((Bool) -> Void)?
    public var onRouteBecameUnavailable: (() -> Void)?
    public var onMediaServicesReset: (() -> Void)?

    private var observersInstalled = false
    private var commandsInstalled = false
    private var handlers = RemoteCommandHandlers()

    private init() {}

    public func configurePlaybackSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
            try session.setActive(true)
        } catch {
            print("[AudioSessionManager] Failed to configure AVAudioSession: \(error)")
        }
        installObserversIfNeeded()
    }

    public func registerRemoteCommands(_ handlers: RemoteCommandHandlers) {
        self.handlers = handlers
        guard !commandsInstalled else { return }
        commandsInstalled = true

        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true

        center.playCommand.addTarget { [weak self] _ in
            self?.handlers.onPlay?()
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            self?.handlers.onPause?()
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.handlers.onTogglePlayPause?()
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            self?.handlers.onNext?()
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            self?.handlers.onPrevious?()
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            self?.handlers.onSeek?(positionEvent.positionTime)
            return .success
        }
    }

    public func updateNowPlaying(
        title: String,
        artist: String,
        album: String?,
        duration: TimeInterval,
        elapsed: TimeInterval,
        rate: Float,
        artworkData: Data? = nil
    ) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: artist,
            MPMediaItemPropertyPlaybackDuration: max(0, duration),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: max(0, elapsed),
            MPNowPlayingInfoPropertyPlaybackRate: rate
        ]
        if let album = album, !album.isEmpty {
            info[MPMediaItemPropertyAlbumTitle] = album
        }
        if let artworkData = artworkData, let image = UIImage(data: artworkData) {
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            info[MPMediaItemPropertyArtwork] = artwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    public func clearNowPlaying() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func installObserversIfNeeded() {
        guard !observersInstalled else { return }
        observersInstalled = true
        let nc = NotificationCenter.default

        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let info = note.userInfo,
                  let rawType = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
            switch type {
            case .began:
                self?.onInterruptionBegan?()
            case .ended:
                let rawOpts = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                let opts = AVAudioSession.InterruptionOptions(rawValue: rawOpts)
                self?.onInterruptionEndedShouldResume?(opts.contains(.shouldResume))
            @unknown default:
                break
            }
        }

        nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            guard let rawReason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason),
                  reason == .oldDeviceUnavailable else { return }
            self?.onRouteBecameUnavailable?()
        }

        nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            self?.onMediaServicesReset?()
        }
    }
}
