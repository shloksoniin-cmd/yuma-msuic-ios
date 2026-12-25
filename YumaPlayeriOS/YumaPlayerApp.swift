import SwiftData
import SwiftUI
import YumaFeatures
import YumaPersistence
import YumaPreferences
import YumaSession

@main
struct YumaPlayerApp: App {
    @StateObject private var container = AppContainer()
    private let modelContainer: ModelContainer

    init() {
        do {
            modelContainer = try YumaModelContainerFactory.makePersistentContainer()
        } catch {
            fatalError("Failed to initialize YumaPlayer SwiftData container: \(error)")
        }
        AudioSessionManager.shared.configurePlaybackSession()
    }

    var body: some Scene {
        WindowGroup {
            RootShellView(container: container)
                .preferredColorScheme(container.preferences.themeMode.swiftUIColorScheme)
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
