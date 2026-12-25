import Foundation
import SwiftData

@MainActor
public final class LibraryCatalogRepository {
    private let context: ModelContext

    public init(context: ModelContext) {
        self.context = context
    }

    public func upsertArtist(_ artist: ArtistModel) throws {
        let id = artist.id
        var desc = FetchDescriptor<ArtistModel>(predicate: #Predicate { $0.id == id })
        desc.fetchLimit = 1
        if let existing = try context.fetch(desc).first {
            existing.name = artist.name
            existing.thumbnailUrl = artist.thumbnailUrl
            existing.channelId = artist.channelId
            existing.lastUpdateTime = Date()
        } else {
            context.insert(artist)
        }
        try context.save()
    }

    public func upsertAlbum(_ album: AlbumModel) throws {
        let id = album.id
        var desc = FetchDescriptor<AlbumModel>(predicate: #Predicate { $0.id == id })
        desc.fetchLimit = 1
        if let existing = try context.fetch(desc).first {
            existing.title = album.title
            existing.year = album.year
            existing.thumbnailUrl = album.thumbnailUrl
            existing.songCount = album.songCount
            existing.lastUpdateTime = Date()
        } else {
            context.insert(album)
        }
        try context.save()
    }

    public func linkSongToArtist(songId: String, artistId: String, position: Int) throws {
        let key = "\(songId)|\(artistId)"
        var desc = FetchDescriptor<SongArtistLink>(predicate: #Predicate { $0.compositeKey == key })
        desc.fetchLimit = 1
        if let existing = try context.fetch(desc).first {
            existing.position = position
        } else {
            context.insert(SongArtistLink(songId: songId, artistId: artistId, position: position))
        }
        try context.save()
    }

    public func linkSongToAlbum(songId: String, albumId: String, index: Int) throws {
        let key = "\(songId)|\(albumId)"
        var desc = FetchDescriptor<SongAlbumLink>(predicate: #Predicate { $0.compositeKey == key })
        desc.fetchLimit = 1
        if let existing = try context.fetch(desc).first {
            existing.index = index
        } else {
            context.insert(SongAlbumLink(songId: songId, albumId: albumId, index: index))
        }
        try context.save()
    }

    public func linkAlbumToArtist(albumId: String, artistId: String, order: Int) throws {
        let key = "\(albumId)|\(artistId)"
        var desc = FetchDescriptor<AlbumArtistLink>(predicate: #Predicate { $0.compositeKey == key })
        desc.fetchLimit = 1
        if let existing = try context.fetch(desc).first {
            existing.order = order
        } else {
            context.insert(AlbumArtistLink(albumId: albumId, artistId: artistId, order: order))
        }
        try context.save()
    }

    public func addRelatedSong(songId: String, relatedSongId: String) throws {
        let key = "\(songId)|\(relatedSongId)"
        var desc = FetchDescriptor<RelatedSongLink>(predicate: #Predicate { $0.compositeKey == key })
        desc.fetchLimit = 1
        if try context.fetch(desc).isEmpty {
            context.insert(RelatedSongLink(songId: songId, relatedSongId: relatedSongId))
            try context.save()
        }
    }

    public func setVideoId(videoId: String, setVideoId: String) throws {
        var desc = FetchDescriptor<SetVideoIdRecord>(predicate: #Predicate { $0.videoId == videoId })
        desc.fetchLimit = 1
        if let existing = try context.fetch(desc).first {
            existing.setVideoId = setVideoId
        } else {
            context.insert(SetVideoIdRecord(videoId: videoId, setVideoId: setVideoId))
        }
        try context.save()
    }

    public func upsertTag(_ tag: TagModel) throws {
        let id = tag.id
        var desc = FetchDescriptor<TagModel>(predicate: #Predicate { $0.id == id })
        desc.fetchLimit = 1
        if let existing = try context.fetch(desc).first {
            existing.name = tag.name
            existing.colorHex = tag.colorHex
        } else {
            context.insert(tag)
        }
        try context.save()
    }

    public func attachTag(playlistId: String, tagId: String) throws {
        let key = "\(playlistId)|\(tagId)"
        var desc = FetchDescriptor<PlaylistTagLink>(predicate: #Predicate { $0.compositeKey == key })
        desc.fetchLimit = 1
        if try context.fetch(desc).isEmpty {
            context.insert(PlaylistTagLink(playlistId: playlistId, tagId: tagId))
            try context.save()
        }
    }

    public func upsertTopMix(_ mix: LibraryTopMix, songIds: [String]) throws {
        let id = mix.id
        var desc = FetchDescriptor<LibraryTopMix>(predicate: #Predicate { $0.id == id })
        desc.fetchLimit = 1
        if let existing = try context.fetch(desc).first {
            existing.title = mix.title
            existing.subtitle = mix.subtitle
            existing.position = mix.position
        } else {
            context.insert(mix)
        }

        let oldEntries = try context.fetch(FetchDescriptor<LibraryTopMixEntry>(predicate: #Predicate { $0.mixId == id }))
        for old in oldEntries { context.delete(old) }
        for (idx, songId) in songIds.enumerated() {
            context.insert(LibraryTopMixEntry(mixId: id, songId: songId, position: idx))
        }
        try context.save()
    }

    public func artistLinks(for songId: String) throws -> [SongArtistLink] {
        try context.fetch(
            FetchDescriptor<SongArtistLink>(
                predicate: #Predicate { $0.songId == songId },
                sortBy: [SortDescriptor(\.position)]
            )
        )
    }

    public func topMixEntries(for mixId: String) throws -> [LibraryTopMixEntry] {
        try context.fetch(
            FetchDescriptor<LibraryTopMixEntry>(
                predicate: #Predicate { $0.mixId == mixId },
                sortBy: [SortDescriptor(\.position)]
            )
        )
    }
}
