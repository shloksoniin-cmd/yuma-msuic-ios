import Foundation

/// Contract matching Android's `:cipher-api` (`CipherEngine`).
/// Phase 2 will implement `JavaScriptCore` (`JSContext`) local player JS deciphering.
public protocol CipherEngine: Sendable {
    func signatureTimestamp(videoId: String) async throws -> Int?
    func resolveStreamURL(videoId: String, signatureCipher: String) async throws -> URL
    func transformNParameter(videoId: String, url: URL) async throws -> URL
}

public enum CipherEngineError: Error, Sendable {
    case notImplemented
    case invalidScript
    case decipherFailed(String)
}
