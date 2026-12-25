import FlacCore
import Foundation
import InnerTube
import Security
import SpotifyCore

public enum KeychainKey: String, CaseIterable, Sendable {
    case spotifyLogin5 = "spotify.login5"
    case spotifyTokens = "spotify.tokens"
    case youtubeAuthState = "youtube.authState"
    case qobuzCredentials = "qobuz.credentials"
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

    public func setCodable<T: Encodable>(_ value: T, for key: KeychainKey) throws {
        let data = try JSONEncoder().encode(value)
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

    public func codable<T: Decodable>(_ type: T.Type, for key: KeychainKey) -> T? {
        guard let data = data(for: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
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

/// Bridges `KeychainStore` directly to `InnerTube`, `SpotifyCore`, and `FlacCore` auth protocols.
public final class KeychainCredentialVault:
    InnerTubeAuthStoring,
    SpotifyCredentialStoring,
    MonochromeSessionStoring,
    QobuzCredentialProviding,
    @unchecked Sendable
{
    public let keychain: KeychainStore

    public init(keychain: KeychainStore = .shared) {
        self.keychain = keychain
    }

    // MARK: InnerTubeAuthStoring
    public func loadAuthState() -> PlaybackAuthState {
        keychain.codable(PlaybackAuthState.self, for: .youtubeAuthState) ?? PlaybackAuthState()
    }

    public func saveAuthState(_ state: PlaybackAuthState) throws {
        try keychain.setCodable(state, for: .youtubeAuthState)
    }

    // MARK: SpotifyCredentialStoring
    public func loadStoredCredential() -> SpotifyStoredCredential? {
        keychain.codable(SpotifyStoredCredential.self, for: .spotifyLogin5)
    }

    public func saveStoredCredential(_ credential: SpotifyStoredCredential) throws {
        try keychain.setCodable(credential, for: .spotifyLogin5)
    }

    public func loadTokenBundle() -> SpotifyTokenBundle? {
        keychain.codable(SpotifyTokenBundle.self, for: .spotifyTokens)
    }

    public func saveTokenBundle(_ bundle: SpotifyTokenBundle) throws {
        try keychain.setCodable(bundle, for: .spotifyTokens)
    }

    public func clearAll() {
        keychain.delete(.spotifyLogin5)
        keychain.delete(.spotifyTokens)
    }

    // MARK: MonochromeSessionStoring
    public func loadSession() -> MonochromeSessionRecord? {
        keychain.codable(MonochromeSessionRecord.self, for: .monochromeSession)
    }

    public func saveSession(_ record: MonochromeSessionRecord?) {
        if let record = record {
            try? keychain.setCodable(record, for: .monochromeSession)
        } else {
            keychain.delete(.monochromeSession)
        }
    }

    // MARK: QobuzCredentialProviding
    public func saveQobuzCredentials(_ creds: QobuzCredentials) throws {
        try keychain.setCodable(creds, for: .qobuzCredentials)
    }

    public func currentCredentials() async -> QobuzCredentials? {
        keychain.codable(QobuzCredentials.self, for: .qobuzCredentials)
    }

    public func markTokenDead(_ token: String) async {
        guard let current = keychain.codable(QobuzCredentials.self, for: .qobuzCredentials),
              current.userAuthToken == token else {
            return
        }
        keychain.delete(.qobuzCredentials)
    }
}
