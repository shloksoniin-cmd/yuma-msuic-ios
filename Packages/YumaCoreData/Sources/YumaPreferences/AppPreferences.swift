import Combine
import Foundation
import YumaCore

/// Reduced background preset catalog: OFF, TONAL, and LAVA only.
public enum HomeBackgroundStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case off = "OFF"
    case tonal = "TONAL"
    case lava = "LAVA"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .off: return "Off"
        case .tonal: return "Tonal"
        case .lava: return "Lava"
        }
    }
}

public enum AppThemeMode: String, Codable, CaseIterable, Sendable {
    case system
    case light
    case dark
}

public enum PreferenceKeys {
    public static let homeBackgroundStyle = "yuma.appearance.homeBackgroundStyle"
    public static let homeBackgroundBrightness = "yuma.appearance.homeBackgroundBrightness"
    public static let themeMode = "yuma.appearance.themeMode"
    public static let pureBlack = "yuma.appearance.pureBlack"
    public static let playbackSource = "yuma.playback.source"
    public static let flacQuality = "yuma.playback.flacQuality"
    public static let losslessOnly = "yuma.playback.losslessOnly"
    public static let audioNormalization = "yuma.playback.normalization"
    public static let spatialAtmosPassthrough = "yuma.playback.spatialAtmosPassthrough"
    public static let maxSongCacheMB = "yuma.cache.maxSongMB"
    public static let maxCanvasCacheMB = "yuma.cache.maxCanvasMB"
    public static let equalizerEnabled = "yuma.eq.enabled"
    public static let equalizerPresetId = "yuma.eq.presetId"
    public static let mixSortDescending = "yuma.library.mixSortDescending" // Fixed Android key collision
}

public final class AppPreferences: ObservableObject {
    public static let shared = AppPreferences()

    private let defaults: UserDefaults

    @Published public var homeBackgroundStyle: HomeBackgroundStyle {
        didSet { defaults.set(homeBackgroundStyle.rawValue, forKey: PreferenceKeys.homeBackgroundStyle) }
    }

    @Published public var themeMode: AppThemeMode {
        didSet { defaults.set(themeMode.rawValue, forKey: PreferenceKeys.themeMode) }
    }

    @Published public var pureBlack: Bool {
        didSet { defaults.set(pureBlack, forKey: PreferenceKeys.pureBlack) }
    }

    @Published public var playbackSource: PlaybackSource {
        didSet { defaults.set(playbackSource.rawValue, forKey: PreferenceKeys.playbackSource) }
    }

    @Published public var flacQuality: FlacQuality {
        didSet { defaults.set(flacQuality.rawValue, forKey: PreferenceKeys.flacQuality) }
    }

    @Published public var spatialAtmosPassthrough: Bool {
        didSet { defaults.set(spatialAtmosPassthrough, forKey: PreferenceKeys.spatialAtmosPassthrough) }
    }

    @Published public var equalizerEnabled: Bool {
        didSet { defaults.set(equalizerEnabled, forKey: PreferenceKeys.equalizerEnabled) }
    }

    @Published public var maxSongCacheMB: Int {
        didSet { defaults.set(maxSongCacheMB, forKey: PreferenceKeys.maxSongCacheMB) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let bgRaw = defaults.string(forKey: PreferenceKeys.homeBackgroundStyle) ?? HomeBackgroundStyle.lava.rawValue
        self.homeBackgroundStyle = HomeBackgroundStyle(rawValue: bgRaw) ?? .lava

        let themeRaw = defaults.string(forKey: PreferenceKeys.themeMode) ?? AppThemeMode.dark.rawValue
        self.themeMode = AppThemeMode(rawValue: themeRaw) ?? .dark

        self.pureBlack = defaults.object(forKey: PreferenceKeys.pureBlack) as? Bool ?? false

        let sourceRaw = defaults.string(forKey: PreferenceKeys.playbackSource) ?? PlaybackSource.flac.rawValue
        self.playbackSource = PlaybackSource(rawValue: sourceRaw) ?? .flac

        let qualityRaw = defaults.string(forKey: PreferenceKeys.flacQuality) ?? FlacQuality.hiRes.rawValue
        self.flacQuality = FlacQuality(rawValue: qualityRaw) ?? .hiRes

        self.spatialAtmosPassthrough = defaults.object(forKey: PreferenceKeys.spatialAtmosPassthrough) as? Bool ?? true
        self.equalizerEnabled = defaults.object(forKey: PreferenceKeys.equalizerEnabled) as? Bool ?? false
        self.maxSongCacheMB = defaults.object(forKey: PreferenceKeys.maxSongCacheMB) as? Int ?? 1024
    }
}
