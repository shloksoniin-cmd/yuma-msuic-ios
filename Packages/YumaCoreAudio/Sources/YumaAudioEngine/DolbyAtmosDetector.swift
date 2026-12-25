import AudioToolbox
import AVFoundation
import CoreMedia
import Foundation
import YumaCore

public enum PlaybackEngineRoute: String, Equatable, Sendable {
    /// Stereo / mono playback via dual-deck `AVAudioEngine` with 10-band EQ + `PeakLimiter`.
    case avAudioEngineStereo
    /// Multichannel / Dolby Atmos (`E-AC-3` / JOC / `AC-3` / `AC-4`) passthrough via `AVPlayer` with Spatial Audio.
    case avPlayerSpatialPassthrough
}

public struct AudioFormatInspection: Equatable, Sendable {
    public let route: PlaybackEngineRoute
    public let badge: AudioSignalBadge
    public let formatSubType: FourCharCode
    public let channelCount: UInt32
    public let sampleRate: Double
    public let isDolbyAtmos: Bool

    public init(
        route: PlaybackEngineRoute,
        badge: AudioSignalBadge,
        formatSubType: FourCharCode,
        channelCount: UInt32,
        sampleRate: Double,
        isDolbyAtmos: Bool
    ) {
        self.route = route
        self.badge = badge
        self.formatSubType = formatSubType
        self.channelCount = channelCount
        self.sampleRate = sampleRate
        self.isDolbyAtmos = isDolbyAtmos
    }
}

/// Inspects local or container audio tracks to detect Dolby Atmos (`E-AC-3` / JOC / `AC-4`)
/// and multichannel streams that must bypass the stereo `AVAudioEngine` EQ pipeline.
public enum DolbyAtmosDetector {
    /// `'ec+3'` (Enhanced AC-3 with Joint Object Coding / Dolby Atmos).
    private static let enhancedAC3JOC: FourCharCode = 0x65632B33
    /// `'ac-4'` (Dolby AC-4).
    private static let dolbyAC4: FourCharCode = 0x61632D34

    public static func inspect(url: URL, allowSpatialPassthrough: Bool = true) async -> AudioFormatInspection {
        let asset = AVURLAsset(url: url)

        guard let tracks = try? await asset.loadTracks(withMediaType: .audio),
              let firstTrack = tracks.first,
              let formatDescriptions = try? await firstTrack.load(.formatDescriptions),
              let description = formatDescriptions.first else {
            return fallbackInspection(for: url)
        }

        let subType = CMFormatDescriptionGetMediaSubType(description)
        let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee
        let channels = asbd?.mChannelsPerFrame ?? 2
        let sampleRate = asbd?.mSampleRate ?? 44_100
        let hasJOCMetadata = detectJOCExtension(in: description)

        let isAtmos = subType == enhancedAC3JOC
            || subType == dolbyAC4
            || (subType == kAudioFormatEnhancedAC3 && hasJOCMetadata)

        let isMultichannelOrDolby = isAtmos
            || subType == kAudioFormatEnhancedAC3
            || subType == kAudioFormatAC3
            || channels > 2

        if isMultichannelOrDolby && allowSpatialPassthrough {
            return AudioFormatInspection(
                route: .avPlayerSpatialPassthrough,
                badge: isAtmos ? .dolbyAtmos : .multichannelSpatial,
                formatSubType: subType,
                channelCount: channels,
                sampleRate: sampleRate,
                isDolbyAtmos: isAtmos
            )
        }

        let badge = resolveStereoBadge(subType: subType, sampleRate: sampleRate, bitsPerSample: asbd?.mBitsPerChannel ?? 0)
        return AudioFormatInspection(
            route: .avAudioEngineStereo,
            badge: badge,
            formatSubType: subType,
            channelCount: channels,
            sampleRate: sampleRate,
            isDolbyAtmos: false
        )
    }

    private static func detectJOCExtension(in description: CMFormatDescription) -> Bool {
        guard let extensions = CMFormatDescriptionGetExtensions(description) as? [String: Any] else {
            return false
        }
        for (key, value) in extensions {
            let lowerKey = key.lowercased()
            if lowerKey.contains("joc") || lowerKey.contains("atmos") || lowerKey.contains("spatial") {
                return true
            }
            if let text = value as? String {
                let lowerValue = text.lowercased()
                if lowerValue.contains("ec+3") || lowerValue.contains("joc") || lowerValue.contains("atmos") {
                    return true
                }
            } else if let data = value as? Data, let ascii = String(data: data, encoding: .isoLatin1)?.lowercased() {
                if ascii.contains("joc") || ascii.contains("ec+3") {
                    return true
                }
            }
        }
        return false
    }

    private static func resolveStereoBadge(
        subType: FourCharCode,
        sampleRate: Double,
        bitsPerSample: UInt32
    ) -> AudioSignalBadge {
        let isLosslessCodec = subType == kAudioFormatFLAC
            || subType == kAudioFormatAppleLossless
            || subType == kAudioFormatLinearPCM
        if isLosslessCodec {
            return (sampleRate > 48_000 || bitsPerSample > 16) ? .hiResLossless : .lossless
        }
        return .aac
    }

    private static func fallbackInspection(for url: URL) -> AudioFormatInspection {
        let ext = url.pathExtension.lowercased()
        let isLossless = ["flac", "alac", "wav", "aiff"].contains(ext)
        return AudioFormatInspection(
            route: .avAudioEngineStereo,
            badge: isLossless ? .lossless : .aac,
            formatSubType: 0,
            channelCount: 2,
            sampleRate: 44_100,
            isDolbyAtmos: false
        )
    }
}
