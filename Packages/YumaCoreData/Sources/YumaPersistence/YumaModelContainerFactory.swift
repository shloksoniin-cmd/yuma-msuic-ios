import Foundation
import SwiftData

public enum YumaModelContainerFactory {
    public static let appGroupIdentifier = "group.re.muwmix.yumaplayer"

    /// Creates the production SwiftData `ModelContainer` for all 21 entities.
    /// Uses App Group storage when entitled, falling back cleanly to the app sandbox otherwise.
    public static func makePersistentContainer(appGroupId: String = appGroupIdentifier) throws -> ModelContainer {
        let schema = Schema(YumaSchema.allModels)
        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupId) {
            let storeURL = groupURL.appendingPathComponent("YumaPlayer.store")
            let config = ModelConfiguration(schema: schema, url: storeURL)
            return try ModelContainer(for: schema, configurations: [config])
        }
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        return try ModelContainer(for: schema, configurations: [config])
    }

    /// Creates an isolated in-memory `ModelContainer` for unit tests and previews.
    public static func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema(YumaSchema.allModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [config])
    }
}
