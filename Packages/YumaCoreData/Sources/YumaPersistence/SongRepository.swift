import Foundation
import SwiftData

@MainActor
public final class SongRepository {
    private let context: ModelContext

    public init(context: ModelContext) {
        self.context = context
    }

    public func upsert(_ song: SongModel) throws {
        let targetId = song.id
        var descriptor = FetchDescriptor<SongModel>(predicate: #Predicate { $0.id == targetId })
        descriptor.fetchLimit = 1
        if let existing = try context.fetch(descriptor).first {
            existing.title = song.title
            existing.duration = song.duration
            existing.thumbnailUrl = song.thumbnailUrl
            existing.albumId = song.albumId
            existing.albumName = song.albumName
            existing.explicit = song.explicit
            existing.year = song.year
            existing.dateModified = song.dateModified ?? Date()
            existing.isrc = song.isrc ?? existing.isrc
            existing.isLocal = song.isLocal
            existing.localBookmarkData = song.localBookmarkData ?? existing.localBookmarkData
        } else {
            context.insert(song)
        }
        try context.save()
    }

    public func song(id: String) throws -> SongModel? {
        var descriptor = FetchDescriptor<SongModel>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    public func setLiked(id: String, liked: Bool, likedYtm: Bool? = nil, likedSpotify: Bool? = nil) throws {
        guard let song = try song(id: id) else { return }
        song.liked = liked
        song.likedDate = liked ? Date() : nil
        if let likedYtm = likedYtm { song.likedYtm = likedYtm }
        if let likedSpotify = likedSpotify { song.likedSpotify = likedSpotify }
        try context.save()
    }

    public func incrementPlayTime(id: String, byMs delta: Int64) throws {
        guard let song = try song(id: id), delta > 0 else { return }
        song.totalPlayTime += delta
        try context.save()
    }

    public func likedSongs() throws -> [SongModel] {
        let descriptor = FetchDescriptor<SongModel>(
            predicate: #Predicate { $0.liked == true },
            sortBy: [SortDescriptor(\.likedDate, order: .reverse)]
        )
        return try context.fetch(descriptor)
    }

    public func localSongs() throws -> [SongModel] {
        let descriptor = FetchDescriptor<SongModel>(
            predicate: #Predicate { $0.isLocal == true },
            sortBy: [SortDescriptor(\.title)]
        )
        return try context.fetch(descriptor)
    }

    public func downloadedSongs() throws -> [SongModel] {
        let descriptor = FetchDescriptor<SongModel>(
            predicate: #Predicate { $0.dateDownload != nil },
            sortBy: [SortDescriptor(\.dateDownload, order: .reverse)]
        )
        return try context.fetch(descriptor)
    }

    public func search(query: String) throws -> [SongModel] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let descriptor = FetchDescriptor<SongModel>(
            predicate: #Predicate { $0.title.localizedStandardContains(trimmed) },
            sortBy: [SortDescriptor(\.title)]
        )
        return try context.fetch(descriptor)
    }

    public func delete(id: String) throws {
        guard let target = try song(id: id) else { return }
        context.delete(target)
        try context.save()
    }
}
