import SwiftData
import SwiftUI
import YDS
import YumaAudioEngine
import YumaFeatures
import YumaPersistence
import YumaPreferences
import YumaSession

@main
struct YumaPlayerApp: App {
    @StateObject private var preferences = AppPreferences.shared
    @StateObject private var spatialRouter = SpatialPassthroughRouter()
    private let modelContainer: ModelContainer

    init() {
        do {
            let schema = Schema(YumaSchema.allModels)
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
            modelContainer = try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Failed to initialize YumaPlayer SwiftData container: \(error)")
        }
        AudioSessionManager.shared.configurePlaybackSession()
    }

    var body: some Scene {
        WindowGroup {
            RootShellView(
                preferences: preferences,
                spatialRouter: spatialRouter
            )
            .preferredColorScheme(preferences.themeMode.swiftUIColorScheme)
        }
        .modelContainer(modelContainer)
    }
}

private extension AppThemeMode {
    var swiftUIColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
