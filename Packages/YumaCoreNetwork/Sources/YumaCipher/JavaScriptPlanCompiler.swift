import Foundation

public enum NTransformState: String, Codable, Equatable, Sendable {
    case required
    case notRequired
    case unknown
}

public struct CompiledCipherPlan: Codable, Equatable, Sendable {
    public let playerId: String
    public let sourceSha256: String
    public let signatureTimestamp: Int?
    public let signatureFunction: String?
    public let signatureProgram: String?
    public let nFunction: String?
    public let nProgram: String?
    public let nTransformState: NTransformState

    public init(
        playerId: String,
        sourceSha256: String,
        signatureTimestamp: Int?,
        signatureFunction: String?,
        signatureProgram: String?,
        nFunction: String?,
        nProgram: String?,
        nTransformState: NTransformState
    ) {
        self.playerId = playerId
        self.sourceSha256 = sourceSha256
        self.signatureTimestamp = signatureTimestamp
        self.signatureFunction = signatureFunction
        self.signatureProgram = signatureProgram
        self.nFunction = nFunction
        self.nProgram = nProgram
        self.nTransformState = nTransformState
    }
}

/// Port of Android's `JavaScriptPlanCompiler.kt` (v3): extracts `sts`, signature & `n`
/// entrypoints, and slices their transitive dependency closure into standalone JS programs.
public enum JavaScriptPlanCompiler {
    private static let maxDeclarations = 128
    private static let maxProgramLength = 1_500_000
    private static let maxDeclarationLength = 64 * 1024

    private static let ignoredIdentifiers: Set<String> = [
        "Array", "BigInt", "Boolean", "Date", "Error", "Function", "Intl", "JSON",
        "Map", "Math", "Number", "Object", "Promise", "RegExp", "Set", "String",
        "Symbol", "Uint8Array", "WeakMap", "WeakSet", "clearInterval", "clearTimeout",
        "decodeURI", "decodeURIComponent", "encodeURI", "encodeURIComponent",
        "isFinite", "isNaN", "parseFloat", "parseInt", "queueMicrotask",
        "setInterval", "setTimeout", "return", "if", "for", "while", "switch",
        "catch", "function", "var", "let", "const", "true", "false", "null",
        "undefined", "NaN", "console", "window", "document", "this", "void"
    ]

    public static func compile(script: RawPlayerScript) -> CompiledCipherPlan {
        let sts = extractSignatureTimestamp(from: script.source)
        let sigName = findSignatureFunction(in: script.source)
        let sigProgram = sigName.flatMap { buildProgram(source: script.source, rootName: $0) }

        let (nState, nName) = findNTransform(in: script.source)
        let nProgram = nName.flatMap { buildProgram(source: script.source, rootName: $0) }

        return CompiledCipherPlan(
            playerId: script.playerId,
            sourceSha256: script.sha256,
            signatureTimestamp: sts,
            signatureFunction: sigProgram == nil ? nil : sigName,
            signatureProgram: sigProgram,
            nFunction: nProgram == nil ? nil : nName,
            nProgram: nProgram,
            nTransformState: nState
        )
    }

    public static func extractSignatureTimestamp(from source: String) -> Int? {
        let patterns = [
            #"signatureTimestamp["']?\s*[:=]\s*(\d{4,8})"#,
            #"["']STS["']\s*:\s*(\d{4,8})"#,
            #"\bsts\s*[:=]\s*(\d{4,8})"#
        ]
        for pattern in patterns {
            if let value = PlayerScriptClient.firstCapture(in: source, pattern: pattern),
               let parsed = Int(value), parsed > 0 {
                return parsed
            }
        }
        return nil
    }

    public static func findSignatureFunction(in source: String) -> String? {
        let patterns = [
            #"\b[A-Za-z0-9_$]+\s*&&\s*\(\s*[A-Za-z0-9_$]+\s*=\s*([A-Za-z0-9_$]{2,})\(\s*\d+\s*,\s*decodeURIComponent\(\s*[A-Za-z0-9_$]+\s*\)\s*\)"#,
            #"\b[A-Za-z0-9_$]+\s*&&\s*\(\s*[A-Za-z0-9_$]+\s*=\s*([A-Za-z0-9_$]{2,})\(\s*decodeURIComponent\(\s*[A-Za-z0-9_$]+\s*\)\s*\)"#,
            #"\bm=([A-Za-z0-9$]{2,})\(\s*decodeURIComponent\(\s*h\.s\s*\)\s*\)"#,
            #"\bc\s*&&\s*\(\s*c\s*=\s*([A-Za-z0-9$]{2,})\(\s*decodeURIComponent\(\s*c\s*\)\s*\)"#,
            #"(?:\b|[^A-Za-z0-9$])([A-Za-z0-9$]{2,})\s*=\s*function\(\s*a\s*\)\s*\{\s*a\s*=\s*a\.split\(\s*["']{2}\s*\)"#,
            #"([A-Za-z0-9_$]+)\s*=\s*function\(\s*([A-Za-z0-9_$]+)\s*\)\s*\{\s*\2\s*=\s*\2\.split\(\s*["']{2}\s*\)\s*;"#,
            #"function\s+([A-Za-z0-9_$]{2,})\s*\(\s*([A-Za-z0-9_$]+)\s*\)\s*\{\s*\2\s*=\s*\2\.split\(\s*["']{2}\s*\)\s*;"#,
            #"\.set\(\s*["'](?:signature|sig)["']\s*,\s*([A-Za-z_$][\w$]*)\("#,
            #"["']signature["']\s*,\s*([A-Za-z_$][\w$]*)\("#
        ]
        for pattern in patterns {
            if let name = PlayerScriptClient.firstCapture(in: source, pattern: pattern), isValidIdentifier(name) {
                return name
            }
        }
        return nil
    }

    public static func findNTransform(in source: String) -> (NTransformState, String?) {
        let directPatterns = [
            #"\.get\(\s*["']n["']\s*\)\s*\)\s*&&\s*\(\s*[A-Za-z_$][\w$]*\s*=\s*([A-Za-z_$][\w$]*)\s*\(\s*[A-Za-z_$][\w$]*\s*\)"#,
            #"\[\s*["']n["']\s*]\s*\)\s*&&\s*\(\s*[A-Za-z_$][\w$]*\s*=\s*([A-Za-z_$][\w$]*)\s*\(\s*[A-Za-z_$][\w$]*\s*\)"#,
            #"\.set\(\s*["']n["']\s*,\s*([A-Za-z_$][\w$]*)\s*\("#
        ]
        for pattern in directPatterns {
            if let name = PlayerScriptClient.firstCapture(in: source, pattern: pattern), isValidIdentifier(name) {
                return (.required, name)
            }
        }

        let indexedPatterns = [
            #"\.get\(\s*["']n["']\s*\)\s*\)\s*&&\s*\(\s*[A-Za-z_$][\w$]*\s*=\s*([A-Za-z_$][\w$]*)\s*\[\s*(\d+)\s*]\s*\("#,
            #"\[\s*["']n["']\s*]\s*\)\s*&&\s*\(\s*[A-Za-z_$][\w$]*\s*=\s*([A-Za-z_$][\w$]*)\s*\[\s*(\d+)\s*]\s*\("#,
            #"\.set\(\s*["']n["']\s*,\s*([A-Za-z_$][\w$]*)\s*\[\s*(\d+)\s*]\s*\("#
        ]
        for pattern in indexedPatterns {
            if let (arrayName, indexStr) = firstTwoCaptures(in: source, pattern: pattern),
               let index = Int(indexStr),
               let resolved = resolveArrayElement(in: source, arrayName: arrayName, index: index),
               isValidIdentifier(resolved) {
                return (.required, resolved)
            }
        }

        let markers = [
            #"["']nn["']\s*\[\s*\+"#,
            #"String\.fromCharCode\(\s*110\s*\)"#,
            #"\.get\(\s*["']n["']\s*\)\s*\)\s*&&"#,
            #"\.set\(\s*["']n["']\s*,"#
        ]
        for pattern in markers {
            if source.range(of: pattern, options: .regularExpression) != nil {
                return (.unknown, nil)
            }
        }
        return (.notRequired, nil)
    }

    public static func buildProgram(source: String, rootName: String) -> String? {
        var queue: [String] = [rootName]
        var seen: Set<String> = []
        var declarations: [(String, String)] = []
        var namespaceOwners: Set<String> = []

        while !queue.isEmpty && declarations.count < maxDeclarations {
            let name = queue.removeFirst()
            if seen.contains(name) || ignoredIdentifiers.contains(name) || namespaceOwners.contains(name) {
                continue
            }
            seen.insert(name)

            guard let declaration = findDeclaration(in: source, name: name),
                  declaration.count <= maxDeclarationLength else {
                continue
            }
            if let dot = name.firstIndex(of: ".") {
                namespaceOwners.insert(String(name[..<dot]))
            }
            declarations.append((name, declaration))

            for dep in extractDependencies(from: declaration) where !seen.contains(dep) && !ignoredIdentifiers.contains(dep) {
                queue.append(dep)
            }
        }

        guard declarations.contains(where: { $0.0 == rootName }) else {
            return nil
        }

        var program = "var window=this;var globalThis=this;var self=this;\n"
        for owner in namespaceOwners.sorted() {
            program += "var \(owner)={};\n"
        }
        program += declarations.reversed().map(\.1).joined(separator: "\n")
        return program.count <= maxProgramLength ? program : nil
    }

    private static func isValidIdentifier(_ text: String) -> Bool {
        text.range(of: #"^[A-Za-z_$][\w$]*$"#, options: .regularExpression) != nil
    }

    private static func resolveArrayElement(in source: String, arrayName: String, index: Int) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: arrayName)
        let pattern = #"(?:^|[;,])\s*(?:var|let|const)?\s*"# + escaped + #"\s*=\s*\[([^\]]*)\]"#
        guard let body = PlayerScriptClient.firstCapture(in: source, pattern: pattern) else { return nil }
        let items = body.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard items.indices.contains(index) else { return nil }
        return items[index]
    }

    private static func firstTwoCaptures(in text: String, pattern: String) -> (String, String)? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges >= 3,
              let r1 = Range(match.range(at: 1), in: text),
              let r2 = Range(match.range(at: 2), in: text) else {
            return nil
        }
        return (String(text[r1]), String(text[r2]))
    }

    private static func extractDependencies(from code: String) -> [String] {
        var deps: [String] = []
        let patterns = [
            #"(?<!\.|\])\b([A-Za-z_$][\w$]*)\s*\("#,
            #"\b([A-Za-z_$][\w$]*\.[A-Za-z_$][\w$]*)\b"#,
            #"\b([A-Za-z_$][\w$]*)\s*(?:\.|\[)"#
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { continue }
            let range = NSRange(code.startIndex..., in: code)
            for match in regex.matches(in: code, options: [], range: range) {
                guard match.numberOfRanges >= 2, let r = Range(match.range(at: 1), in: code) else { continue }
                let token = String(code[r])
                if let dot = token.firstIndex(of: "."), ignoredIdentifiers.contains(String(token[..<dot])) {
                    continue
                }
                deps.append(token)
            }
        }
        return deps
    }

    private static func findDeclaration(in source: String, name: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        // 1. function foo(...) { ... }
        let fnPattern = #"(?:^|[;,\n\s])function\s+"# + escaped + #"\s*\("#
        if let regex = try? NSRegularExpression(pattern: fnPattern, options: []) {
            let range = NSRange(source.startIndex..., in: source)
            if let match = regex.firstMatch(in: source, options: [], range: range),
               let startRange = Range(match.range, in: source) {
                var start = startRange.lowerBound
                while start < source.endIndex && (source[start] == ";" || source[start] == "," || source[start].isWhitespace) {
                    start = source.index(after: start)
                }
                if let openBrace = source[start...].firstIndex(of: "{"),
                   let closeBrace = findMatchingBrace(in: source, openBrace: openBrace) {
                    var end = source.index(after: closeBrace)
                    if end < source.endIndex && source[end] == ";" {
                        end = source.index(after: end)
                    }
                    let slice = String(source[start..<end])
                    return slice.hasSuffix(";") ? slice : slice + ";"
                }
            }
        }

        // 2. [var|let|const] foo = ...
        let assignPrefix = name.contains(".") ? #"(?:^|[;,\n])\s*"# : #"(?:^|[;,\n])\s*(?:var|let|const)?\s*"#
        let assignPattern = assignPrefix + escaped + #"\s*=(?![=>])"#
        if let regex = try? NSRegularExpression(pattern: assignPattern, options: []) {
            let range = NSRange(source.startIndex..., in: source)
            if let match = regex.firstMatch(in: source, options: [], range: range),
               let matchRange = Range(match.range, in: source) {
                var start = matchRange.lowerBound
                while start < source.endIndex && (source[start] == ";" || source[start] == "," || source[start].isWhitespace) {
                    start = source.index(after: start)
                }
                let rhsStart = skipWhitespace(in: source, from: matchRange.upperBound)
                if source[rhsStart...].hasPrefix("function"),
                   let openBrace = source[rhsStart...].firstIndex(of: "{"),
                   let closeBrace = findMatchingBrace(in: source, openBrace: openBrace) {
                    var end = source.index(after: closeBrace)
                    if end < source.endIndex && source[end] == ";" {
                        end = source.index(after: end)
                    }
                    let slice = String(source[start..<end])
                    return slice.hasSuffix(";") ? slice : slice + ";"
                }
                if let end = findInitializerEnd(in: source, from: rhsStart) {
                    let slice = String(source[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
                    return slice.hasSuffix(";") ? slice : slice + ";"
                }
            }
        }
        return nil
    }

    private static func skipWhitespace(in source: String, from start: String.Index) -> String.Index {
        var idx = start
        while idx < source.endIndex && source[idx].isWhitespace {
            idx = source.index(after: idx)
        }
        return idx
    }

    private static func findMatchingBrace(in source: String, openBrace: String.Index) -> String.Index? {
        var depth = 0
        var idx = openBrace
        var quote: Character?
        var escaped = false

        while idx < source.endIndex {
            let ch = source[idx]
            if let activeQuote = quote {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == activeQuote {
                    quote = nil
                }
            } else {
                if ch == "\"" || ch == "'" || ch == "`" {
                    quote = ch
                } else if ch == "{" {
                    depth += 1
                } else if ch == "}" {
                    depth -= 1
                    if depth == 0 {
                        return idx
                    }
                }
            }
            idx = source.index(after: idx)
        }
        return nil
    }

    private static func findInitializerEnd(in source: String, from start: String.Index) -> String.Index? {
        var paren = 0
        var bracket = 0
        var brace = 0
        var quote: Character?
        var escaped = false
        var scanned = 0
        var idx = start

        while idx < source.endIndex && scanned < maxDeclarationLength {
            let ch = source[idx]
            if let activeQuote = quote {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == activeQuote {
                    quote = nil
                }
            } else {
                switch ch {
                case "\"", "'", "`": quote = ch
                case "(": paren += 1
                case ")": paren = max(0, paren - 1)
                case "[": bracket += 1
                case "]": bracket = max(0, bracket - 1)
                case "{": brace += 1
                case "}": brace = max(0, brace - 1)
                case ";", ",":
                    if paren == 0 && bracket == 0 && brace == 0 {
                        return idx
                    }
                default: break
                }
            }
            idx = source.index(after: idx)
            scanned += 1
        }
        return nil
    }
}
