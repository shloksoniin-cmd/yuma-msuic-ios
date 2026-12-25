import Foundation

public struct BackupCategory: OptionSet, Codable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let library = BackupCategory(rawValue: 1 << 0)
    public static let settings = BackupCategory(rawValue: 1 << 1)
    /// Explicitly opt-in only; excludes all Keychain keys unless selected.
    public static let accounts = BackupCategory(rawValue: 1 << 2)
}

public struct BackupManifest: Codable, Sendable {
    public let schemaVersion: Int
    public let createdAt: Date
    public let appVersion: String
    public let categories: Int

    public init(schemaVersion: Int = 1, createdAt: Date = Date(), appVersion: String = "1.0.0", categories: BackupCategory) {
        self.schemaVersion = schemaVersion
        self.createdAt = createdAt
        self.appVersion = appVersion
        self.categories = categories.rawValue
    }
}
