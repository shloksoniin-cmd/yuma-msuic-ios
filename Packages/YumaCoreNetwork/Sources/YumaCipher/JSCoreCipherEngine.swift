import Foundation
import JavaScriptCore

/// Sandboxed `JavaScriptCore` implementation of `CipherEngine` replacing Rhino/QuickJS.
public actor JSCoreCipherEngine: CipherEngine {
    private static let maxInputLength = 16_384
    private static let maxOutputLength = 32_768
    private static let safeOutputPattern = #"^[A-Za-z0-9._~!$&'()*+,;=:@/?%-]+$"#

    private let scriptProvider: PlayerScriptProviding
    private var cachedPlan: CompiledCipherPlan?
    private var refreshedShaForFailure: Set<String> = []

    public init(scriptProvider: PlayerScriptProviding = PlayerScriptClient()) {
        self.scriptProvider = scriptProvider
    }

    public func signatureTimestamp(videoId: String) async throws -> Int? {
        let plan = try await loadPlan(videoId: videoId, forceRefresh: false)
        return plan.signatureTimestamp
    }

    public func resolveStreamURL(videoId: String, signatureCipher: String) async throws -> URL {
        let params = Self.parseFormQuery(signatureCipher)
        guard let rawURL = params["url"],
              let signature = params["s"],
              let baseURL = URL(string: rawURL) else {
            throw CipherEngineError.decipherFailed("Malformed signatureCipher")
        }
        let spKey = params["sp"] ?? "signature"

        let deciphered: String
        do {
            let plan = try await loadPlan(videoId: videoId, forceRefresh: false)
            deciphered = try execute(plan: plan, isSignature: true, input: signature)
        } catch {
            // Self-heal once per player script hash by forcing a refresh.
            let plan = try await loadPlan(videoId: videoId, forceRefresh: true)
            guard !refreshedShaForFailure.contains(plan.sourceSha256) else { throw error }
            refreshedShaForFailure.insert(plan.sourceSha256)
            deciphered = try execute(plan: plan, isSignature: true, input: signature)
        }

        guard let signedURL = Self.replacingQueryItem(url: baseURL, name: spKey, value: deciphered) else {
            throw CipherEngineError.decipherFailed("Failed to rebuild signed URL")
        }
        return try await transformNParameter(videoId: videoId, url: signedURL)
    }

    public func transformNParameter(videoId: String, url: URL) async throws -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let nValue = components.queryItems?.first(where: { $0.name == "n" })?.value,
              !nValue.isEmpty else {
            return url
        }

        let plan = try await loadPlan(videoId: videoId, forceRefresh: false)
        if plan.nTransformState == .notRequired {
            return url
        }
        guard plan.nProgram != nil, plan.nFunction != nil else {
            return url
        }

        let transformed = try execute(plan: plan, isSignature: false, input: nValue)
        var items = components.queryItems ?? []
        if let idx = items.firstIndex(where: { $0.name == "n" }) {
            items[idx] = URLQueryItem(name: "n", value: transformed)
        }
        components.queryItems = items
        return components.url ?? url
    }

    /// Executes a compiled standalone JS program inside a fresh `JSContext` with safe guards.
    public static func evaluateJS(program: String, functionName: String, argument: String) throws -> String {
        guard argument.count <= maxInputLength else {
            throw CipherEngineError.decipherFailed("Input exceeds length limit")
        }
        guard let context = JSContext() else {
            throw CipherEngineError.decipherFailed("Unable to allocate JSContext")
        }
        var jsError: String?
        context.exceptionHandler = { _, exception in
            jsError = exception?.toString() ?? "Unknown JavaScript exception"
        }
        context.evaluateScript(program)
        if let jsError = jsError {
            throw CipherEngineError.decipherFailed(jsError)
        }

        guard let fn = context.objectForKeyedSubscript(functionName),
              !fn.isUndefined,
              let resultValue = fn.call(withArguments: [argument]) else {
            throw CipherEngineError.decipherFailed(jsError ?? "Function '\(functionName)' not found")
        }
        if let jsError = jsError {
            throw CipherEngineError.decipherFailed(jsError)
        }
        guard let output = resultValue.toString(),
              !output.isEmpty,
              output.count <= maxOutputLength,
              output.range(of: safeOutputPattern, options: .regularExpression) != nil else {
            throw CipherEngineError.decipherFailed("Invalid cipher output")
        }
        return output
    }

    private func loadPlan(videoId: String, forceRefresh: Bool) async throws -> CompiledCipherPlan {
        if !forceRefresh, let cachedPlan = cachedPlan {
            return cachedPlan
        }
        let script = try await scriptProvider.getPlayerScript(videoId: videoId, forceRefresh: forceRefresh)
        let plan = JavaScriptPlanCompiler.compile(script: script)
        cachedPlan = plan
        return plan
    }

    private func execute(plan: CompiledCipherPlan, isSignature: Bool, input: String) throws -> String {
        let program = isSignature ? plan.signatureProgram : plan.nProgram
        let fnName = isSignature ? plan.signatureFunction : plan.nFunction
        guard let program = program, let fnName = fnName else {
            throw CipherEngineError.decipherFailed(isSignature ? "Missing signature program" : "Missing n program")
        }
        return try Self.evaluateJS(program: program, functionName: fnName, argument: input)
    }

    private static func parseFormQuery(_ query: String) -> [String: String] {
        var result: [String: String] = [:]
        for pair in query.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = String(parts[0]).removingPercentEncoding ?? String(parts[0])
            let value = String(parts[1]).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? String(parts[1])
            result[key] = value
        }
        return result
    }

    private static func replacingQueryItem(url: URL, name: String, value: String) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        var items = components.queryItems ?? []
        if let idx = items.firstIndex(where: { $0.name == name }) {
            items[idx] = URLQueryItem(name: name, value: value)
        } else {
            items.append(URLQueryItem(name: name, value: value))
        }
        components.queryItems = items
        return components.url
    }
}
