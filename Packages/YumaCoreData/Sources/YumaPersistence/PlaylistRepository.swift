import Foundation
import SwiftData

@MainActor
public final class PlaylistRepository {
    private let context: ModelContext

    public init(context: ModelContext) {
        self.context = context
    }

    /// Inserts or updates a playlist, protecting `browseId` uniqueness just like Android's partial unique index.
    public func upsert(_ playlist: PlaylistModel) throws {
        let targetId = playlist.id
        var byId = FetchDescriptor<PlaylistModel>(predicate: #Predicate { $0.id == targetId })
        byId.fetchLimit = 1

        if let existing = try context.fetch(byId).first {
            existing.name = playlist.name
            existing.thumbnailUrl = playlist.thumbnailUrl
            existing.isHidden = playlist.isHidden
            existing.lastUpdateTime = Date()
            try context.save()
            return
        }

        if let browseId = playlist.browseId, !browseId.isEmpty {
            let targetBrowseId: String? = browseId
            var byBrowse = FetchDescriptor<PlaylistModel>(predicate: #Predicate { $0.browseId == targetBrowseId })
            byBrowse.fetchLimit = 1
            if let duplicate = try context.fetch(byBrowse).first {
                duplicate.name = playlist.name
                duplicate.thumbnailUrl = playlist.thumbnailUrl
                duplicate.lastUpdateTime = Date()
                try context.save()
                return
            }
        }

        context.insert(playlist)
        try context.save()
    }

    public func allPlaylists(includeHidden: Bool = false) throws -> [PlaylistModel] {
        let descriptor: FetchDescriptor<PlaylistModel>
        if includeHidden {
            descriptor = FetchDescriptor<PlaylistModel>(sortBy: [SortDescriptor(\.customOrder), SortDescriptor(\.name)])
        } else {
            descriptor = FetchDescriptor<PlaylistModel>(
                predicate: #Predicate { $0.isHidden == false },
                sortBy: [SortDescriptor(\.customOrder), SortDescriptor(\.name)]
            )
        }
        return try context.fetch(descriptor)
    }

    public func appendSong(playlistId: String, songId: String, setVideoId: String? = nil) throws {
        let current = try entries(for: playlistId)
        let nextPos = (current.map(\.position).max() ?? -1) + 1
        context.insert(PlaylistSongEntry(playlistId: playlistId, songId: songId, position: nextPos, setVideoId: setVideoId))
        try context.save()
    }

    public func entries(for playlistId: String) throws -> [PlaylistSongEntry] {
        let descriptor = FetchDescriptor<PlaylistSongEntry>(
            predicate: #Predicate { $0.playlistId == playlistId },
            sortBy: [SortDescriptor(\.position)]
        )
        return try context.fetch(descriptor)
    }

    public func moveSong(playlistId: String, fromIndex: Int, toIndex: Int) throws {
        var list = try entries(for: playlistId)
        guard list.indices.contains(fromIndex), list.indices.contains(toIndex), fromIndex != toIndex else {
            return
        }
        let item = list.remove(at: fromIndex)
        list.insert(item, at: toIndex)
        for (idx, entry) in list.enumerated() {
            entry.position = idx
        }
        try context.save()
    }

    public func removeEntry(id: String) throws {
        var descriptor = FetchDescriptor<PlaylistSongEntry>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let entry = try context.fetch(descriptor).first else { return }
        let playlistId = entry.playlistId
        context.delete(entry)
        let remaining = try entries(for: playlistId).filter { $0.id != id }
        for (idx, row) in remaining.enumerated() {
            row.position = idx
        }
        try context.save()
    }
}
