import Foundation

/// In-memory resolved stream URL cache with expiry safety margin (60s) and LRU cap (256 entries).
public actor StreamURLCache {
    private struct Entry {
        let stream: ResolvedStream
        let expiresAt: Date
        var lastAccess: Date
    }

    private let maxEntries: Int
    private let safetyMargin: TimeInterval
    private var entries: [String: Entry] = [:]

    public init(maxEntries: Int = 256, safetyMargin: TimeInterval = 60) {
        self.maxEntries = maxEntries
        self.safetyMargin = safetyMargin
    }

    public func get(key: String, now: Date = Date()) -> ResolvedStream? {
        guard var entry = entries[key] else { return nil }
        if now.addingTimeInterval(safetyMargin) >= entry.expiresAt {
            entries.removeValue(forKey: key)
            return nil
        }
        entry.lastAccess = now
        entries[key] = entry
        return entry.stream
    }

    public func set(_ stream: ResolvedStream, forKey key: String, defaultTTL: TimeInterval = 300, now: Date = Date()) {
        let expiry = stream.expiresAt ?? now.addingTimeInterval(defaultTTL)
        entries[key] = Entry(stream: stream, expiresAt: expiry, lastAccess: now)
        evictIfNeeded()
    }

    public func invalidate(key: String) {
        entries.removeValue(forKey: key)
    }

    public func clear() {
        entries.removeAll()
    }

    private func evictIfNeeded() {
        guard entries.count > maxEntries else { return }
        let sorted = entries.sorted { $0.value.lastAccess < $1.value.lastAccess }
        let overflow = entries.count - maxEntries
        for (key, _) in sorted.prefix(overflow) {
            entries.removeValue(forKey: key)
        }
    }
}
