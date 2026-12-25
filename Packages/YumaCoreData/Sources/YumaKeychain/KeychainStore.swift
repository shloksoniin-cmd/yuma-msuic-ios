import Foundation
import Security

public enum KeychainKey: String, CaseIterable, Sendable {
    case spotifyLogin5 = "spotify.login5"
    case spotifyTokens = "spotify.tokens"
    case youtubeCookie = "youtube.cookie"
    case youtubeVisitorData = "youtube.visitorData"
    case youtubeDataSyncId = "youtube.dataSyncId"
    case youtubePoToken = "youtube.poToken"
    case qobuzUserAuthToken = "qobuz.userAuthToken"
    case qobuzAppSecret = "qobuz.appSecret"
    case monochromeSession = "monochrome.session"
    case aiApiKey = "ai.apiKey"
    case proxyUsername = "proxy.username"
    case proxyPassword = "proxy.password"
}

public enum KeychainError: Error, Sendable {
    case unexpectedStatus(OSStatus)
    case encodingFailed
}

/// Encrypted iOS Keychain storage replacing Android's mixed KeyStore / plaintext DataStore.
public final class KeychainStore: Sendable {
    public static let shared = KeychainStore()
    private let service: String

    public init(service: String = "re.muwmix.yumaplayer.ios.secrets") {
        self.service = service
    }

    public func setData(_ data: Data, for key: KeychainKey) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue
        ]
        SecItemDelete(query as CFDictionary)

        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock

        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    public func setString(_ value: String, for key: KeychainKey) throws {
        guard let data = value.data(using: .utf8) else {
            throw KeychainError.encodingFailed
        }
        try setData(data, for: key)
    }

    public func data(for key: KeychainKey) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    public func string(for key: KeychainKey) -> String? {
        guard let data = data(for: key) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func delete(_ key: KeychainKey) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue
        ]
        SecItemDelete(query as CFDictionary)
    }
}
