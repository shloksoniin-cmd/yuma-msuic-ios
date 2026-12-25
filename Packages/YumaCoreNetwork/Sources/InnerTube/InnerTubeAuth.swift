import Foundation
import YumaCore

public struct PlaybackAuthState: Codable, Equatable, Sendable {
    public var cookie: String?
    public var visitorData: String?
    public var dataSyncId: String?
    public var poToken: String?
    public var poTokenGvs: String?
    public var poTokenPlayer: String?
    public var webClientPoTokenEnabled: Bool

    public init(
        cookie: String? = nil,
        visitorData: String? = nil,
        dataSyncId: String? = nil,
        poToken: String? = nil,
        poTokenGvs: String? = nil,
        poTokenPlayer: String? = nil,
        webClientPoTokenEnabled: Bool = false
    ) {
        self.cookie = cookie
        self.visitorData = visitorData
        self.dataSyncId = dataSyncId
        self.poToken = poToken
        self.poTokenGvs = poTokenGvs
        self.poTokenPlayer = poTokenPlayer
        self.webClientPoTokenEnabled = webClientPoTokenEnabled
    }

    private static let loginCookieNames = [
        "SAPISID",
        "__Secure-3PAPISID",
        "__Secure-1PAPISID",
        "APISID"
    ]

    public var loginCookieValue: String? {
        guard let cookie = cookie, !cookie.isEmpty else { return nil }
        var map: [String: String] = [:]
        for part in cookie.split(separator: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            let key = trimmed[..<eq].trimmingCharacters(in: .whitespaces)
            let value = trimmed[trimmed.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if !value.isEmpty {
                map[key] = value
            }
        }
        for name in Self.loginCookieNames {
            if let value = map[name] { return value }
        }
        return nil
    }

    public var hasLoginCookie: Bool { loginCookieValue != nil }

    public var hasPlaybackLoginContext: Bool {
        hasLoginCookie && !(dataSyncId?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    public var delegatedSessionId: String? {
        guard let dataSyncId = dataSyncId else { return nil }
        return dataSyncId.components(separatedBy: "||").first.flatMap { $0.isEmpty ? nil : $0 }
    }

    public var fingerprint: String {
        let fields = [
            cookie ?? "",
            visitorData ?? "",
            dataSyncId ?? "",
            poToken ?? "",
            poTokenGvs ?? "",
            poTokenPlayer ?? "",
            webClientPoTokenEnabled ? "1" : "0"
        ]
        return YumaCrypto.sha1Hex(fields.joined(separator: "\u{0000}"))
    }

    public func sapisidHashHeader(origin: String, timestampSeconds: Int64 = Int64(Date().timeIntervalSince1970)) -> String? {
        guard let value = loginCookieValue else { return nil }
        let input = "\(timestampSeconds) \(value) \(origin)"
        let hash = YumaCrypto.sha1Hex(input)
        return "SAPISIDHASH \(timestampSeconds)_\(hash)"
    }
}

public protocol InnerTubeAuthStoring: Sendable {
    func loadAuthState() -> PlaybackAuthState
    func saveAuthState(_ state: PlaybackAuthState) throws
}

public actor AuthSessionStore {
    private var state: PlaybackAuthState
    private let backingStore: InnerTubeAuthStoring?

    public init(initialState: PlaybackAuthState = PlaybackAuthState(), backingStore: InnerTubeAuthStoring? = nil) {
        self.backingStore = backingStore
        self.state = backingStore?.loadAuthState() ?? initialState
    }

    public func currentState() -> PlaybackAuthState {
        state
    }

    public func update(_ newState: PlaybackAuthState) {
        state = newState
        try? backingStore?.saveAuthState(newState)
    }

    public func setVisitorData(_ visitorData: String) {
        state.visitorData = visitorData
        try? backingStore?.saveAuthState(state)
    }
}

public enum VisitorDataExtractor {
    public static let regexPattern = #"^Cg[ts][A-Za-z0-9_%-]{20,}"#

    public static func extract(fromSwJsData raw: String) -> String? {
        let trimmed = raw.count > 5 ? String(raw.dropFirst(5)) : raw
        guard let data = trimmed.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }

        if let root = json as? [Any],
           let first = root.first as? [Any],
           first.count > 2,
           let slot = first[2] as? [Any] {
            for item in slot {
                if let str = item as? String, matches(str) {
                    return str
                }
            }
        }
        return findRecursively(in: json)
    }

    private static func matches(_ candidate: String) -> Bool {
        candidate.range(of: regexPattern, options: .regularExpression) != nil
    }

    private static func findRecursively(in node: Any) -> String? {
        if let str = node as? String {
            return matches(str) ? str : nil
        }
        if let array = node as? [Any] {
            for element in array {
                if let found = findRecursively(in: element) { return found }
            }
        }
        if let dict = node as? [String: Any] {
            for value in dict.values {
                if let found = findRecursively(in: value) { return found }
            }
        }
        return nil
    }
}
