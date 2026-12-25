import Combine
import Foundation
import YumaCore

public enum AppGroupConstants {
    public static let identifier = "group.re.muwmix.yumaplayer"

    /// Resolves App Group `UserDefaults` when entitled, falling back cleanly to `.standard`
    /// on unsigned builds or unprovisioned Simulator runs.
    public static func resolvedDefaults(suiteName: String = identifier) -> UserDefaults {
        if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: suiteName) != nil,
           let groupDefaults = UserDefaults(suiteName: suiteName) {
            return groupDefaults
        }
        return .standard
    }
}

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
    public static let albumSortDescending = "yuma.library.albumSortDescending"
    /// Fixed Android `PreferenceKeys.kt` key collision where `MixSortDescendingKey` reused `"albumSortDescending"`.
    public static let mixSortDescending = "yuma.library.mixSortDescending"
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

    @Published public var losslessOnly: Bool {
        didSet { defaults.set(losslessOnly, forKey: PreferenceKeys.losslessOnly) }
    }

    @Published public var audioNormalization: Bool {
        didSet { defaults.set(audioNormalization, forKey: PreferenceKeys.audioNormalization) }
    }

    @Published public var spatialAtmosPassthrough: Bool {
        didSet { defaults.set(spatialAtmosPassthrough, forKey: PreferenceKeys.spatialAtmosPassthrough) }
    }

    @Published public var equalizerEnabled: Bool {
        didSet { defaults.set(equalizerEnabled, forKey: PreferenceKeys.equalizerEnabled) }
    }

    @Published public var equalizerPresetId: String {
        didSet { defaults.set(equalizerPresetId, forKey: PreferenceKeys.equalizerPresetId) }
    }

    @Published public var maxSongCacheMB: Int {
        didSet { defaults.set(maxSongCacheMB, forKey: PreferenceKeys.maxSongCacheMB) }
    }

    @Published public var maxCanvasCacheMB: Int {
        didSet { defaults.set(maxCanvasCacheMB, forKey: PreferenceKeys.maxCanvasCacheMB) }
    }

    @Published public var albumSortDescending: Bool {
        didSet { defaults.set(albumSortDescending, forKey: PreferenceKeys.albumSortDescending) }
    }

    @Published public var mixSortDescending: Bool {
        didSet { defaults.set(mixSortDescending, forKey: PreferenceKeys.mixSortDescending) }
    }

    public init(defaults: UserDefaults = AppGroupConstants.resolvedDefaults()) {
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

        self.losslessOnly = defaults.object(forKey: PreferenceKeys.losslessOnly) as? Bool ?? false
        self.audioNormalization = defaults.object(forKey: PreferenceKeys.audioNormalization) as? Bool ?? true
        self.spatialAtmosPassthrough = defaults.object(forKey: PreferenceKeys.spatialAtmosPassthrough) as? Bool ?? true
        self.equalizerEnabled = defaults.object(forKey: PreferenceKeys.equalizerEnabled) as? Bool ?? false
        self.equalizerPresetId = defaults.string(forKey: PreferenceKeys.equalizerPresetId) ?? "flat"
        self.maxSongCacheMB = defaults.object(forKey: PreferenceKeys.maxSongCacheMB) as? Int ?? 1024
        self.maxCanvasCacheMB = defaults.object(forKey: PreferenceKeys.maxCanvasCacheMB) as? Int ?? 256
        self.albumSortDescending = defaults.object(forKey: PreferenceKeys.albumSortDescending) as? Bool ?? false
        self.mixSortDescending = defaults.object(forKey: PreferenceKeys.mixSortDescending) as? Bool ?? false
    }
}
