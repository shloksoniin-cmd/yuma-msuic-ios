import Foundation

public enum HTTPClientError: Error, Equatable, Sendable {
    case invalidURL(String)
    case nonHTTPResponse
    case httpStatus(code: Int, body: String, retryAfterSeconds: Int?)
    case emptyResponse
}

public protocol HTTPPerforming: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public final class URLSessionHTTPClient: HTTPPerforming, @unchecked Sendable {
    private let session: URLSession
    private let maxAttempts: Int
    private let initialRetryDelaySeconds: Double

    public init(
        session: URLSession = HTTPTransportFactory.makeSession(),
        maxAttempts: Int = 3,
        initialRetryDelaySeconds: Double = 0.5
    ) {
        self.session = session
        self.maxAttempts = max(1, maxAttempts)
        self.initialRetryDelaySeconds = initialRetryDelaySeconds
    }

    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var lastError: Error?
        for attempt in 1...maxAttempts {
            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw HTTPClientError.nonHTTPResponse
                }
                return (data, http)
            } catch let error as URLError where attempt < maxAttempts && Self.isTransient(error) {
                lastError = error
                let delay = initialRetryDelaySeconds * pow(2.0, Double(attempt - 1))
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            } catch {
                throw error
            }
        }
        throw lastError ?? HTTPClientError.nonHTTPResponse
    }

    private static func isTransient(_ error: URLError) -> Bool {
        switch error.code {
        case .timedOut, .networkConnectionLost, .cannotConnectToHost, .notConnectedToInternet:
            return true
        default:
            return false
        }
    }
}

public extension HTTPURLResponse {
    var retryAfterSeconds: Int? {
        for (key, value) in allHeaderFields {
            if String(describing: key).lowercased() == "retry-after",
               let seconds = Int(String(describing: value).trimmingCharacters(in: .whitespaces)) {
                return seconds
            }
        }
        return nil
    }

    func header(named name: String) -> String? {
        let target = name.lowercased()
        for (key, value) in allHeaderFields {
            if String(describing: key).lowercased() == target {
                return String(describing: value)
            }
        }
        return nil
    }
}

/// Request coalescing & TTL cache mirroring Android's `SharedCalls`.
public actor SharedCalls<Key: Hashable & Sendable, Value: Sendable> {
    private struct CacheEntry {
        let value: Value
        let expiresAt: Date
    }

    private let maxEntries: Int
    private var cache: [Key: CacheEntry] = [:]
    private var inFlight: [Key: Task<Value, Error>] = [:]

    public init(maxEntries: Int = 128) {
        self.maxEntries = maxEntries
    }

    public func getOrFetch(
        key: Key,
        ttl: TimeInterval,
        now: Date = Date(),
        operation: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        if let entry = cache[key], now < entry.expiresAt {
            return entry.value
        }
        if let existing = inFlight[key] {
            return try await existing.value
        }
        let task = Task {
            try await operation()
        }
        inFlight[key] = task
        do {
            let value = try await task.value
            inFlight.removeValue(forKey: key)
            if cache.count >= maxEntries, let oldest = cache.min(by: { $0.value.expiresAt < $1.value.expiresAt })?.key {
                cache.removeValue(forKey: oldest)
            }
            cache[key] = CacheEntry(value: value, expiresAt: now.addingTimeInterval(ttl))
            return value
        } catch {
            inFlight.removeValue(forKey: key)
            throw error
        }
    }

    public func clear() {
        cache.removeAll()
    }
}
