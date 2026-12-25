import Foundation
import SwiftData

@MainActor
public final class HistoryAndAnalyticsRepository {
    private let context: ModelContext

    public init(context: ModelContext) {
        self.context = context
    }

    public func recordPlay(songId: String, playTimeMs: Int64, at date: Date = Date()) throws {
        context.insert(PlaybackEvent(songId: songId, timestamp: date, playTime: playTimeMs))

        let comps = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: date)
        let year = comps.year ?? 2026
        let month = comps.month ?? 1
        let key = "\(songId)|\(year)|\(month)"
        var desc = FetchDescriptor<MonthlyPlayCount>(predicate: #Predicate { $0.compositeKey == key })
        desc.fetchLimit = 1
        if let existing = try context.fetch(desc).first {
            existing.count += 1
        } else {
            context.insert(MonthlyPlayCount(songId: songId, year: year, month: month, count: 1))
        }
        try context.save()
    }

    public func addSearchQuery(_ query: String) throws {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var desc = FetchDescriptor<SearchHistoryEntry>(predicate: #Predicate { $0.query == trimmed })
        desc.fetchLimit = 1
        if let existing = try context.fetch(desc).first {
            existing.createdAt = Date()
        } else {
            context.insert(SearchHistoryEntry(query: trimmed))
        }
        try context.save()
    }

    public func recentSearchQueries(limit: Int = 20) throws -> [SearchHistoryEntry] {
        var desc = FetchDescriptor<SearchHistoryEntry>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        desc.fetchLimit = limit
        return try context.fetch(desc)
    }

    public func mostPlayedSongs(limit: Int = 20) throws -> [SongModel] {
        var desc = FetchDescriptor<SongModel>(
            predicate: #Predicate { $0.totalPlayTime > 0 },
            sortBy: [SortDescriptor(\.totalPlayTime, order: .reverse)]
        )
        desc.fetchLimit = limit
        return try context.fetch(desc)
    }

    public func quickPicks(limit: Int = 20) throws -> [SongModel] {
        var desc = FetchDescriptor<PlaybackEvent>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
        desc.fetchLimit = limit * 3
        let events = try context.fetch(desc)
        var seen: Set<String> = []
        var ids: [String] = []
        for event in events where !seen.contains(event.songId) {
            seen.insert(event.songId)
            ids.append(event.songId)
            if ids.count >= limit { break }
        }
        var results: [SongModel] = []
        for id in ids {
            var sDesc = FetchDescriptor<SongModel>(predicate: #Predicate { $0.id == id })
            sDesc.fetchLimit = 1
            if let song = try context.fetch(sDesc).first {
                results.append(song)
            }
        }
        return results
    }

    public func forgottenFavorites(olderThanDays days: Int = 30, limit: Int = 20, now: Date = Date()) throws -> [SongModel] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: now) ?? now
        let recentEvents = try context.fetch(FetchDescriptor<PlaybackEvent>(predicate: #Predicate { $0.timestamp >= cutoff }))
        let recentIds = Set(recentEvents.map(\.songId))
        let candidates = try context.fetch(
            FetchDescriptor<SongModel>(
                predicate: #Predicate { $0.totalPlayTime > 0 },
                sortBy: [SortDescriptor(\.totalPlayTime, order: .reverse)]
            )
        )
        return Array(candidates.filter { !recentIds.contains($0.id) }.prefix(limit))
    }

    public func playCount(songId: String, year: Int, month: Int) throws -> Int {
        let key = "\(songId)|\(year)|\(month)"
        var desc = FetchDescriptor<MonthlyPlayCount>(predicate: #Predicate { $0.compositeKey == key })
        desc.fetchLimit = 1
        return try context.fetch(desc).first?.count ?? 0
    }
}
