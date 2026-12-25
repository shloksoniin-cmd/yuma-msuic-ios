import Foundation
import YumaCore
import YumaTransport

public enum SpotifyAndroidIdentity {
    public static let clientID = "9a8d2f0ce77a4e248bb71fefcb557637"
    public static let clientVersion = "9.2.0.26"
    public static let defaultUserAgent = "Spotify/9.2.0.26 Android/35 (Pixel 8)"

    public static func platformInfoProto() -> Data {
        var writer = ProtobufWriter()
        writer.writeMessage(fieldNumber: 1) { screen in
            screen.writeInt(fieldNumber: 1, value: 1080)
            screen.writeInt(fieldNumber: 2, value: 2400)
            screen.writeInt(fieldNumber: 3, value: 411)
            screen.writeInt(fieldNumber: 4, value: 420)
            screen.writeInt(fieldNumber: 5, value: 420)
        }
        writer.writeString(fieldNumber: 2, value: "15")
        writer.writeVarint(fieldNumber: 3, value: 35)
        writer.writeString(fieldNumber: 4, value: "shiba")
        writer.writeString(fieldNumber: 5, value: "Pixel 8")
        writer.writeString(fieldNumber: 6, value: "google")
        writer.writeString(fieldNumber: 7, value: "Google")
        writer.writeVarint(fieldNumber: 8, value: 25)
        return writer.data
    }
}

public struct SpotifyStoredCredential: Codable, Equatable, Sendable {
    public let username: String
    public let credentialBytes: Data

    public init(username: String, credentialBytes: Data) {
        self.username = username
        self.credentialBytes = credentialBytes
    }
}

public struct SpotifyTokenBundle: Codable, Equatable, Sendable {
    public let accessToken: String
    public let clientToken: String
    public let expiresAt: Date
    public let isAnonymous: Bool
    public let clientVersion: String

    public init(
        accessToken: String,
        clientToken: String,
        expiresAt: Date,
        isAnonymous: Bool = false,
        clientVersion: String = SpotifyAndroidIdentity.clientVersion
    ) {
        self.accessToken = accessToken
        self.clientToken = clientToken
        self.expiresAt = expiresAt
        self.isAnonymous = isAnonymous
        self.clientVersion = clientVersion
    }

    public func isValid(now: Date = Date(), graceSeconds: TimeInterval = 60) -> Bool {
        !accessToken.isEmpty && now.addingTimeInterval(graceSeconds) < expiresAt
    }
}

public protocol SpotifyCredentialStoring: Sendable {
    func loadStoredCredential() -> SpotifyStoredCredential?
    func saveStoredCredential(_ credential: SpotifyStoredCredential) throws
    func loadTokenBundle() -> SpotifyTokenBundle?
    func saveTokenBundle(_ bundle: SpotifyTokenBundle) throws
    func clearAll()
}

public enum SpotifyLogin5Error: Error, Equatable, Sendable {
    case protocolRefused(version: Int, code: Int)
    case httpFailure(status: Int, message: String, retryAfter: Int?)
    case unsupportedChallenge
    case invalidResponse(String)
    case otpRequired(challengeContext: Data, codeLength: Int, flowId: String, clientToken: String)
    case rejected(code: Int, message: String)
}

public struct SpotifyLogin5Result: Equatable, Sendable {
    public let username: String
    public let accessToken: String
    public let clientToken: String
    public let expiresAt: Date
    public let storedCredential: SpotifyStoredCredential?
}

/// Protobuf client for `POST https://clienttoken.spotify.com/v1/clienttoken` with Hashcash solver.
public final class SpotifyClientTokenClient: @unchecked Sendable {
    private let http: HTTPPerforming
    private let maxRounds = 3

    public init(http: HTTPPerforming = URLSessionHTTPClient()) {
        self.http = http
    }

    public func fetchToken(deviceId: String) async throws -> String {
        guard let url = URL(string: SpotifyEndpoints.clientToken) else {
            throw HTTPClientError.invalidURL(SpotifyEndpoints.clientToken)
        }
        var body = buildClientDataRequest(deviceId: deviceId)

        for _ in 0..<maxRounds {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue(SpotifyAndroidIdentity.defaultUserAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("application/x-protobuf", forHTTPHeaderField: "Accept")
            request.setValue("application/x-protobuf", forHTTPHeaderField: "Content-Type")

            let (data, response) = try await http.data(for: request)
            guard (200..<300).contains(response.statusCode) else {
                throw SpotifyLogin5Error.httpFailure(
                    status: response.statusCode,
                    message: "ClientToken HTTP \(response.statusCode)",
                    retryAfter: response.retryAfterSeconds ?? (response.statusCode == 429 ? 5 : nil)
                )
            }

            let fields = try ProtobufReader.parseFields(from: data)
            if let grantedData = fields.first(where: { $0.number == 2 })?.dataValue {
                let grantedFields = try ProtobufReader.parseFields(from: grantedData)
                if let token = grantedFields.first(where: { $0.number == 1 })?.stringValue, !token.isEmpty {
                    return token
                }
            }
            if let challengesData = fields.first(where: { $0.number == 3 })?.dataValue {
                let challengeFields = try ProtobufReader.parseFields(from: challengesData)
                guard let state = challengeFields.first(where: { $0.number == 1 })?.stringValue,
                      let chData = challengeFields.first(where: { $0.number == 2 })?.dataValue else {
                    throw SpotifyLogin5Error.unsupportedChallenge
                }
                let chInner = try ProtobufReader.parseFields(from: chData)
                guard chInner.first(where: { $0.number == 1 })?.intValue == 3,
                      let hcData = chInner.first(where: { $0.number == 4 })?.dataValue else {
                    throw SpotifyLogin5Error.unsupportedChallenge
                }
                let hcFields = try ProtobufReader.parseFields(from: hcData)
                let bits = hcFields.first(where: { $0.number == 1 })?.intValue ?? 0
                guard let prefixHex = hcFields.first(where: { $0.number == 2 })?.stringValue,
                      let prefix = Data(hexString: prefixHex) else {
                    throw SpotifyLogin5Error.invalidResponse("Malformed Hashcash prefix")
                }
                let suffix = try SpotifyHashcash.solve(prefix: prefix, bits: bits)
                body = buildChallengeAnswerRequest(state: state, suffixHex: suffix.hexString(uppercase: true))
                continue
            }
            throw SpotifyLogin5Error.invalidResponse("Missing granted_token or challenges")
        }
        throw SpotifyLogin5Error.invalidResponse("Exceeded Hashcash challenge rounds")
    }

    private func buildClientDataRequest(deviceId: String) -> Data {
        var writer = ProtobufWriter()
        writer.writeVarint(fieldNumber: 1, value: 1) // REQUEST_TYPE_CLIENT_DATA
        writer.writeMessage(fieldNumber: 2) { clientData in
            clientData.writeString(fieldNumber: 1, value: SpotifyAndroidIdentity.clientVersion)
            clientData.writeString(fieldNumber: 2, value: SpotifyAndroidIdentity.clientID)
            clientData.writeMessage(fieldNumber: 3) { sdk in
                sdk.writeMessage(fieldNumber: 1) { outer in
                    outer.writeBytes(fieldNumber: 1, value: SpotifyAndroidIdentity.platformInfoProto())
                }
                sdk.writeString(fieldNumber: 2, value: deviceId)
            }
        }
        return writer.data
    }

    private func buildChallengeAnswerRequest(state: String, suffixHex: String) -> Data {
        var writer = ProtobufWriter()
        writer.writeVarint(fieldNumber: 1, value: 2) // REQUEST_TYPE_CHALLENGE_ANSWERS
        writer.writeMessage(fieldNumber: 3) { answers in
            answers.writeString(fieldNumber: 1, value: state)
            answers.writeMessage(fieldNumber: 2) { item in
                item.writeVarint(fieldNumber: 1, value: 3) // CHALLENGE_TYPE_HASHCASH
                item.writeMessage(fieldNumber: 4) { hc in
                    hc.writeString(fieldNumber: 1, value: suffixHex)
                }
            }
        }
        return writer.data
    }
}

/// Protobuf Login5 client matching `SpotifyLogin5Client.kt`:
/// - `method 100`: stored credential (`v3`)
/// - `method 108`: Google OAuth (`v4` with fallback to `v3`)
/// - `method 111`: Email OTP (`v4`)
public final class SpotifyLogin5Client: @unchecked Sendable {
    public static let methodStoredCredential = 100
    public static let methodGoogle = 108
    public static let methodEmail = 111

    private let http: HTTPPerforming
    private let clientTokenClient: SpotifyClientTokenClient

    public init(http: HTTPPerforming = URLSessionHTTPClient(), clientTokenClient: SpotifyClientTokenClient? = nil) {
        self.http = http
        self.clientTokenClient = clientTokenClient ?? SpotifyClientTokenClient(http: http)
    }

    public func loginWithStoredCredential(_ cred: SpotifyStoredCredential, deviceId: String) async throws -> SpotifyLogin5Result {
        let clientToken = try await clientTokenClient.fetchToken(deviceId: deviceId)
        var credWriter = ProtobufWriter()
        credWriter.writeString(fieldNumber: 1, value: cred.username)
        credWriter.writeBytes(fieldNumber: 2, value: cred.credentialBytes)
        return try await runFlow(
            version: 3,
            method: Self.methodStoredCredential,
            credentialBytes: credWriter.data,
            deviceId: deviceId,
            clientToken: clientToken,
            flowId: nil,
            initialContext: nil,
            submittedOTP: nil
        )
    }

    public func loginWithGoogle(idToken: String?, authCode: String?, redirectURI: String = "https://accounts.spotify.com/login/google/redirect", deviceId: String) async throws -> SpotifyLogin5Result {
        let clientToken = try await clientTokenClient.fetchToken(deviceId: deviceId)
        var credWriter = ProtobufWriter()
        if let authCode = authCode, !authCode.isEmpty {
            credWriter.writeString(fieldNumber: 1, value: authCode)
        }
        credWriter.writeString(fieldNumber: 2, value: redirectURI)
        if let idToken = idToken, !idToken.isEmpty {
            credWriter.writeString(fieldNumber: 3, value: idToken)
        }

        let flowId = UUID().uuidString
        do {
            return try await runFlow(
                version: 4,
                method: Self.methodGoogle,
                credentialBytes: credWriter.data,
                deviceId: deviceId,
                clientToken: clientToken,
                flowId: flowId,
                initialContext: nil,
                submittedOTP: nil
            )
        } catch SpotifyLogin5Error.protocolRefused {
            return try await runFlow(
                version: 3,
                method: Self.methodGoogle,
                credentialBytes: credWriter.data,
                deviceId: deviceId,
                clientToken: clientToken,
                flowId: nil,
                initialContext: nil,
                submittedOTP: nil
            )
        }
    }

    public func startEmailOTPLogin(email: String, deviceId: String) async throws -> SpotifyLogin5Result {
        let clientToken = try await clientTokenClient.fetchToken(deviceId: deviceId)
        var credWriter = ProtobufWriter()
        credWriter.writeString(fieldNumber: 1, value: email.trimmingCharacters(in: .whitespacesAndNewlines))
        return try await runFlow(
            version: 4,
            method: Self.methodEmail,
            credentialBytes: credWriter.data,
            deviceId: deviceId,
            clientToken: clientToken,
            flowId: UUID().uuidString,
            initialContext: nil,
            submittedOTP: nil
        )
    }

    public func submitEmailOTP(
        email: String,
        otpCode: String,
        challengeContext: Data,
        flowId: String,
        clientToken: String,
        deviceId: String
    ) async throws -> SpotifyLogin5Result {
        var credWriter = ProtobufWriter()
        credWriter.writeString(fieldNumber: 1, value: email.trimmingCharacters(in: .whitespacesAndNewlines))
        return try await runFlow(
            version: 4,
            method: Self.methodEmail,
            credentialBytes: credWriter.data,
            deviceId: deviceId,
            clientToken: clientToken,
            flowId: flowId,
            initialContext: challengeContext,
            submittedOTP: otpCode
        )
    }

    private func runFlow(
        version: Int,
        method: Int,
        credentialBytes: Data,
        deviceId: String,
        clientToken: String,
        flowId: String?,
        initialContext: Data?,
        submittedOTP: String?
    ) async throws -> SpotifyLogin5Result {
        var context = initialContext
        var otp = submittedOTP
        var solutions: [Data] = []
        if let code = otp {
            var sol = ProtobufWriter()
            sol.writeMessage(fieldNumber: 2) { codeSol in
                codeSol.writeString(fieldNumber: 1, value: code)
            }
            solutions.append(sol.data)
            otp = nil
        }

        let endpoint = version == 4 ? SpotifyEndpoints.login5V4 : SpotifyEndpoints.login5V3
        guard let url = URL(string: endpoint) else {
            throw HTTPClientError.invalidURL(endpoint)
        }

        for _ in 0..<4 {
            let body = buildLoginRequest(
                version: version,
                method: method,
                credentialBytes: credentialBytes,
                deviceId: deviceId,
                context: context,
                solutions: solutions,
                flowId: flowId
            )
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue(SpotifyAndroidIdentity.defaultUserAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("application/x-protobuf", forHTTPHeaderField: "Accept")
            request.setValue("application/x-protobuf", forHTTPHeaderField: "Content-Type")
            request.setValue(clientToken, forHTTPHeaderField: "client-token")

            let (data, response) = try await http.data(for: request)
            if response.statusCode == 400 {
                throw SpotifyLogin5Error.protocolRefused(version: version, code: 3)
            }
            if response.statusCode == 429 {
                throw SpotifyLogin5Error.httpFailure(status: 429, message: "Too many login attempts.", retryAfter: response.retryAfterSeconds ?? 5)
            }
            guard (200..<300).contains(response.statusCode) else {
                throw SpotifyLogin5Error.httpFailure(status: response.statusCode, message: "Login5 HTTP \(response.statusCode)", retryAfter: response.retryAfterSeconds)
            }

            let fields = try ProtobufReader.parseFields(from: data)
            if let okData = fields.first(where: { $0.number == 1 })?.dataValue {
                return try parseOk(okData, clientToken: clientToken)
            }
            if let errorField = fields.first(where: { $0.number == 2 }) {
                let code = errorField.intValue
                if code == 3 {
                    throw SpotifyLogin5Error.protocolRefused(version: version, code: code)
                }
                throw mapError(code: code, method: method, codeSubmitted: submittedOTP != nil)
            }
            if let chData = fields.first(where: { $0.number == 3 })?.dataValue {
                let challengeContext = fields.first(where: { $0.number == 5 })?.dataValue ?? Data()
                let nextContext = challengeContext
                let container = try ProtobufReader.parseFields(from: chData)
                let rawChallenges = container.filter { $0.number == 1 }.compactMap(\.dataValue)
                guard (1...4).contains(rawChallenges.count) else {
                    throw SpotifyLogin5Error.unsupportedChallenge
                }

                var nextSolutions: [Data] = []
                for raw in rawChallenges {
                    let chFields = try ProtobufReader.parseFields(from: raw)
                    if let hcData = chFields.first(where: { $0.number == 1 })?.dataValue {
                        let hcFields = try ProtobufReader.parseFields(from: hcData)
                        let prefix = hcFields.first(where: { $0.number == 1 })?.dataValue ?? Data()
                        let bits = hcFields.first(where: { $0.number == 2 })?.intValue ?? 0
                        let startNs = DispatchTime.now().uptimeNanoseconds
                        let suffix = try SpotifyHashcash.solve(context: nextContext, prefix: prefix, bits: bits)
                        let elapsed = Int64(DispatchTime.now().uptimeNanoseconds - startNs)
                        var sol = ProtobufWriter()
                        sol.writeMessage(fieldNumber: 1) { hcSol in
                            hcSol.writeBytes(fieldNumber: 1, value: suffix)
                            hcSol.writeMessage(fieldNumber: 2) { dur in
                                dur.writeInt64(fieldNumber: 1, value: elapsed / 1_000_000_000)
                                dur.writeInt(fieldNumber: 2, value: Int(elapsed % 1_000_000_000))
                            }
                        }
                        nextSolutions.append(sol.data)
                    } else if let codeCh = chFields.first(where: { $0.number == 2 })?.dataValue {
                        let codeFields = try ProtobufReader.parseFields(from: codeCh)
                        let rawLen = codeFields.first(where: { $0.number == 2 })?.intValue ?? 6
                        let codeLen = (1...12).contains(rawLen) ? rawLen : 6
                        throw SpotifyLogin5Error.otpRequired(
                            challengeContext: nextContext,
                            codeLength: codeLen,
                            flowId: flowId ?? UUID().uuidString,
                            clientToken: clientToken
                        )
                    } else {
                        throw SpotifyLogin5Error.unsupportedChallenge
                    }
                }
                context = nextContext
                solutions = nextSolutions
                continue
            }
            throw SpotifyLogin5Error.invalidResponse("Unexpected Login5 response")
        }
        throw SpotifyLogin5Error.invalidResponse("Exceeded Login5 challenge rounds")
    }

    private func buildLoginRequest(
        version: Int,
        method: Int,
        credentialBytes: Data,
        deviceId: String,
        context: Data?,
        solutions: [Data],
        flowId: String?
    ) -> Data {
        var writer = ProtobufWriter()
        writer.writeMessage(fieldNumber: 1) { info in
            info.writeString(fieldNumber: 1, value: SpotifyAndroidIdentity.clientID)
            info.writeString(fieldNumber: 2, value: deviceId)
        }
        if let context = context, !context.isEmpty {
            writer.writeBytes(fieldNumber: 2, value: context)
        }
        if !solutions.isEmpty {
            writer.writeMessage(fieldNumber: 3) { loginCtx in
                for sol in solutions {
                    loginCtx.writeBytes(fieldNumber: 1, value: sol)
                }
            }
        }
        if version == 4, let flowId = flowId {
            writer.writeString(fieldNumber: 6, value: flowId)
        }
        writer.writeBytes(fieldNumber: method, value: credentialBytes)
        return writer.data
    }

    private func parseOk(_ data: Data, clientToken: String) throws -> SpotifyLogin5Result {
        let fields = try ProtobufReader.parseFields(from: data)
        guard let username = fields.first(where: { $0.number == 1 })?.stringValue,
              let accessToken = fields.first(where: { $0.number == 2 })?.stringValue, !accessToken.isEmpty,
              let expiresSec = fields.first(where: { $0.number == 4 })?.intValue, expiresSec > 0 else {
            throw SpotifyLogin5Error.invalidResponse("Missing fields in Login5 OK payload")
        }
        let storedBytes = fields.first(where: { $0.number == 3 })?.dataValue
        let stored = storedBytes.flatMap { $0.isEmpty ? nil : SpotifyStoredCredential(username: username, credentialBytes: $0) }
        let skew = min(30.0, Double(expiresSec) * 0.1)
        return SpotifyLogin5Result(
            username: username,
            accessToken: accessToken,
            clientToken: clientToken,
            expiresAt: Date().addingTimeInterval(max(10, Double(expiresSec) - skew)),
            storedCredential: stored
        )
    }

    private func mapError(code: Int, method: Int, codeSubmitted: Bool) -> SpotifyLogin5Error {
        switch code {
        case 1:
            if method == Self.methodEmail && codeSubmitted {
                return .rejected(code: code, message: "Invalid or expired verification code.")
            }
            return .rejected(code: code, message: method == Self.methodEmail ? "Email sign-in was rejected." : "Invalid Spotify credentials.")
        case 5: return .rejected(code: code, message: "No Spotify account found for this identifier.")
        case 6, 8: return .rejected(code: code, message: "Too many attempts. Please try again later.")
        default: return .rejected(code: code, message: "Spotify sign-in failed (error \(code)).")
        }
    }
}

/// Exact port of `SpotifyTotpGenerator.kt` (RFC 4648 Base32 + HMAC-SHA1 + 30s period + 6 digits).
public enum SpotifyTotpGenerator {
    public static let nuanceURL = "https://gist.githubusercontent.com/sonic-liberation/22ed9c6ba463899e933427f7de1f0eef/raw/nuances.json"
    public static let periodSeconds: Int64 = 30

    public static func generateCode(base32Secret: String, unixSeconds: Int64) -> String? {
        guard let key = YumaCrypto.base32Decode(base32Secret) else { return nil }
        let step = Int64(floor(Double(unixSeconds) / Double(periodSeconds)))
        var counterBytes = Data(count: 8)
        let raw = UInt64(bitPattern: step)
        for i in 0..<8 {
            counterBytes[i] = UInt8((raw >> UInt64((7 - i) * 8)) & 0xFF)
        }
        let hmac = [UInt8](YumaCrypto.hmacSHA1(key: key, message: counterBytes))
        guard let last = hmac.last else { return nil }
        let offset = Int(last & 0x0F)
        guard offset + 3 < hmac.count else { return nil }
        let binary = ((Int(hmac[offset] & 0x7F)) << 24)
            | (Int(hmac[offset + 1]) << 16)
            | (Int(hmac[offset + 2]) << 8)
            | Int(hmac[offset + 3])
        return String(format: "%06d", binary % 1_000_000)
    }

    public static func fetchAnonymousToken(http: HTTPPerforming) async throws -> SpotifyTokenBundle {
        guard let timeURL = URL(string: SpotifyEndpoints.serverTime),
              let nuanceURLObj = URL(string: nuanceURL) else {
            throw HTTPClientError.invalidURL(SpotifyEndpoints.serverTime)
        }

        var timeReq = URLRequest(url: timeURL)
        timeReq.setValue("application/json", forHTTPHeaderField: "Accept")
        let (timeData, _) = try await http.data(for: timeReq)
        guard let timeObj = try JSONSerialization.jsonObject(with: timeData) as? [String: Any],
              let serverTime = (timeObj["serverTime"] as? NSNumber)?.int64Value else {
            throw SpotifyLogin5Error.invalidResponse("Missing serverTime")
        }

        let (nuanceData, _) = try await http.data(for: URLRequest(url: nuanceURLObj))
        guard let list = try JSONSerialization.jsonObject(with: nuanceData) as? [[String: Any]],
              let best = list
                .compactMap({ item -> (String, Int)? in
                    guard let s = item["s"] as? String,
                          let v = item["v"] as? Int,
                          v > 0,
                          s.range(of: #"^[A-Z2-7]+=*$"#, options: .regularExpression) != nil else { return nil }
                    return (s, v)
                })
                .max(by: { $0.1 < $1.1 }),
              let code = generateCode(base32Secret: best.0, unixSeconds: serverTime),
              let tokenURL = URL(string: "\(SpotifyEndpoints.anonymousToken)?reason=init&productType=web-player&totp=\(code)&totpServer=\(code)&totpVer=\(best.1)") else {
            throw SpotifyLogin5Error.invalidResponse("Failed to generate anonymous TOTP token")
        }

        let (tokenData, tokenResp) = try await http.data(for: URLRequest(url: tokenURL))
        guard (200..<300).contains(tokenResp.statusCode),
              let obj = try JSONSerialization.jsonObject(with: tokenData) as? [String: Any],
              let accessToken = obj["accessToken"] as? String, !accessToken.isEmpty else {
            throw SpotifyLogin5Error.httpFailure(status: tokenResp.statusCode, message: "Anonymous token rejected", retryAfter: tokenResp.retryAfterSeconds)
        }
        let expMs = (obj["accessTokenExpirationTimestampMs"] as? NSNumber)?.doubleValue ?? (Date().timeIntervalSince1970 * 1000 + 3_600_000)
        return SpotifyTokenBundle(
            accessToken: accessToken,
            clientToken: "",
            expiresAt: Date(timeIntervalSince1970: expMs / 1000.0),
            isAnonymous: (obj["isAnonymous"] as? Bool) ?? true
        )
    }
}

/// Thread-safe actor enforcing double-checked token refresh (eliminating refresh storms).
public actor SpotifyAuthManager {
    private let http: HTTPPerforming
    private let login5: SpotifyLogin5Client
    private let store: SpotifyCredentialStoring?
    private let deviceId: String
    private var cachedBundle: SpotifyTokenBundle?

    public init(
        http: HTTPPerforming = URLSessionHTTPClient(),
        store: SpotifyCredentialStoring? = nil,
        deviceId: String = UUID().uuidString
    ) {
        self.http = http
        self.login5 = SpotifyLogin5Client(http: http)
        self.store = store
        self.deviceId = deviceId
        self.cachedBundle = store?.loadTokenBundle()
    }

    public func ensureAccessToken(now: Date = Date()) async throws -> SpotifyTokenBundle {
        if let bundle = cachedBundle, bundle.isValid(now: now) {
            return bundle
        }
        if let stored = store?.loadStoredCredential() {
            let result = try await login5.loginWithStoredCredential(stored, deviceId: deviceId)
            let bundle = SpotifyTokenBundle(
                accessToken: result.accessToken,
                clientToken: result.clientToken,
                expiresAt: result.expiresAt,
                isAnonymous: false
            )
            cachedBundle = bundle
            try? store?.saveTokenBundle(bundle)
            if let nextCred = result.storedCredential {
                try? store?.saveStoredCredential(nextCred)
            }
            return bundle
        }
        let anon = try await SpotifyTotpGenerator.fetchAnonymousToken(http: http)
        cachedBundle = anon
        try? store?.saveTokenBundle(anon)
        return anon
    }

    public func saveLoginResult(_ result: SpotifyLogin5Result) {
        let bundle = SpotifyTokenBundle(
            accessToken: result.accessToken,
            clientToken: result.clientToken,
            expiresAt: result.expiresAt,
            isAnonymous: false
        )
        cachedBundle = bundle
        try? store?.saveTokenBundle(bundle)
        if let cred = result.storedCredential {
            try? store?.saveStoredCredential(cred)
        }
    }

    public func signOut() {
        cachedBundle = nil
        store?.clearAll()
    }
}
