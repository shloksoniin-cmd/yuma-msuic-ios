import Foundation
import SwiftData

/// Complete 21-entity SwiftData schema mirroring Android Room v39 (`song.db`).
/// Uses single-property `@Attribute(.unique)` composite keys for iOS 17 compatibility.
public enum YumaSchema {
    public static let allModels: [any PersistentModel.Type] = [
        SongModel.self,
        ArtistModel.self,
        AlbumModel.self,
        PlaylistModel.self,
        SongArtistLink.self,
        SongAlbumLink.self,
        AlbumArtistLink.self,
        PlaylistSongEntry.self,
        SearchHistoryEntry.self,
        AudioFormatRecord.self,
        LyricsRecord.self,
        PlaybackEvent.self,
        RelatedSongLink.self,
        SetVideoIdRecord.self,
        MonthlyPlayCount.self,
        TagModel.self,
        PlaylistTagLink.self,
        LibraryTopMix.self,
        LibraryTopMixEntry.self,
        SpotifyMatchRecord.self,
        TrackAnalysisRecord.self
    ]
}

@Model
public final class SongModel {
    @Attribute(.unique) public var id: String
    public var title: String
    public var duration: Int
    public var thumbnailUrl: String?
    public var albumId: String?
    public var albumName: String?
    public var explicit: Bool
    public var year: Int?
    public var date: Date?
    public var dateModified: Date?
    public var liked: Bool
    public var likedDate: Date?
    public var totalPlayTime: Int64
    public var inLibrary: Date?
    public var dateDownload: Date?
    public var isLocal: Bool
    public var localBookmarkData: Data?
    public var isrc: String?
    public var likedYtm: Bool
    public var likedSpotify: Bool

    public init(
        id: String,
        title: String,
        duration: Int = 0,
        thumbnailUrl: String? = nil,
        albumId: String? = nil,
        albumName: String? = nil,
        explicit: Bool = false,
        year: Int? = nil,
        date: Date? = nil,
        dateModified: Date? = nil,
        liked: Bool = false,
        likedDate: Date? = nil,
        totalPlayTime: Int64 = 0,
        inLibrary: Date? = nil,
        dateDownload: Date? = nil,
        isLocal: Bool = false,
        localBookmarkData: Data? = nil,
        isrc: String? = nil,
        likedYtm: Bool = false,
        likedSpotify: Bool = false
    ) {
        self.id = id
        self.title = title
        self.duration = duration
        self.thumbnailUrl = thumbnailUrl
        self.albumId = albumId
        self.albumName = albumName
        self.explicit = explicit
        self.year = year
        self.date = date
        self.dateModified = dateModified
        self.liked = liked
        self.likedDate = likedDate
        self.totalPlayTime = totalPlayTime
        self.inLibrary = inLibrary
        self.dateDownload = dateDownload
        self.isLocal = isLocal
        self.localBookmarkData = localBookmarkData
        self.isrc = isrc
        self.likedYtm = likedYtm
        self.likedSpotify = likedSpotify
    }
}

@Model
public final class ArtistModel {
    @Attribute(.unique) public var id: String
    public var name: String
    public var thumbnailUrl: String?
    public var channelId: String?
    public var lastUpdateTime: Date
    public var bookmarkedAt: Date?
    public var blockedAt: Date?
    public var isLocal: Bool

    public init(
        id: String,
        name: String,
        thumbnailUrl: String? = nil,
        channelId: String? = nil,
        lastUpdateTime: Date = Date(),
        bookmarkedAt: Date? = nil,
        blockedAt: Date? = nil,
        isLocal: Bool = false
    ) {
        self.id = id
        self.name = name
        self.thumbnailUrl = thumbnailUrl
        self.channelId = channelId
        self.lastUpdateTime = lastUpdateTime
        self.bookmarkedAt = bookmarkedAt
        self.blockedAt = blockedAt
        self.isLocal = isLocal
    }
}

@Model
public final class AlbumModel {
    @Attribute(.unique) public var id: String
    public var playlistId: String?
    public var title: String
    public var year: Int?
    public var thumbnailUrl: String?
    public var themeColor: Int?
    public var songCount: Int
    public var duration: Int
    public var explicit: Bool
    public var lastUpdateTime: Date
    public var bookmarkedAt: Date?
    public var likedDate: Date?
    public var inLibrary: Date?
    public var isLocal: Bool

    public init(
        id: String,
        playlistId: String? = nil,
        title: String,
        year: Int? = nil,
        thumbnailUrl: String? = nil,
        themeColor: Int? = nil,
        songCount: Int = 0,
        duration: Int = 0,
        explicit: Bool = false,
        lastUpdateTime: Date = Date(),
        bookmarkedAt: Date? = nil,
        likedDate: Date? = nil,
        inLibrary: Date? = nil,
        isLocal: Bool = false
    ) {
        self.id = id
        self.playlistId = playlistId
        self.title = title
        self.year = year
        self.thumbnailUrl = thumbnailUrl
        self.themeColor = themeColor
        self.songCount = songCount
        self.duration = duration
        self.explicit = explicit
        self.lastUpdateTime = lastUpdateTime
        self.bookmarkedAt = bookmarkedAt
        self.likedDate = likedDate
        self.inLibrary = inLibrary
        self.isLocal = isLocal
    }
}

@Model
public final class PlaylistModel {
    @Attribute(.unique) public var id: String
    public var name: String
    public var browseId: String?
    public var spotifyId: String?
    public var spotifySourceId: String?
    public var createdAt: Date
    public var lastUpdateTime: Date
    public var isEditable: Bool
    public var bookmarkedAt: Date?
    public var remoteSongCount: Int?
    public var playEndpointParams: String?
    public var thumbnailUrl: String?
    public var shuffleEndpointParams: String?
    public var radioEndpointParams: String?
    public var customOrder: Int
    public var isLocal: Bool
    public var isAutoSync: Bool
    public var songSortType: String
    public var songSortDescending: Bool
    public var isHidden: Bool

    public init(
        id: String,
        name: String,
        browseId: String? = nil,
        spotifyId: String? = nil,
        spotifySourceId: String? = nil,
        createdAt: Date = Date(),
        lastUpdateTime: Date = Date(),
        isEditable: Bool = true,
        bookmarkedAt: Date? = nil,
        remoteSongCount: Int? = nil,
        playEndpointParams: String? = nil,
        thumbnailUrl: String? = nil,
        shuffleEndpointParams: String? = nil,
        radioEndpointParams: String? = nil,
        customOrder: Int = 0,
        isLocal: Bool = false,
        isAutoSync: Bool = false,
        songSortType: String = "CUSTOM",
        songSortDescending: Bool = false,
        isHidden: Bool = false
    ) {
        self.id = id
        self.name = name
        self.browseId = browseId
        self.spotifyId = spotifyId
        self.spotifySourceId = spotifySourceId
        self.createdAt = createdAt
        self.lastUpdateTime = lastUpdateTime
        self.isEditable = isEditable
        self.bookmarkedAt = bookmarkedAt
        self.remoteSongCount = remoteSongCount
        self.playEndpointParams = playEndpointParams
        self.thumbnailUrl = thumbnailUrl
        self.shuffleEndpointParams = shuffleEndpointParams
        self.radioEndpointParams = radioEndpointParams
        self.customOrder = customOrder
        self.isLocal = isLocal
        self.isAutoSync = isAutoSync
        self.songSortType = songSortType
        self.songSortDescending = songSortDescending
        self.isHidden = isHidden
    }
}

@Model
public final class SongArtistLink {
    @Attribute(.unique) public var compositeKey: String
    public var songId: String
    public var artistId: String
    public var position: Int

    public init(songId: String, artistId: String, position: Int) {
        self.compositeKey = "\(songId)|\(artistId)"
        self.songId = songId
        self.artistId = artistId
        self.position = position
    }
}

@Model
public final class SongAlbumLink {
    @Attribute(.unique) public var compositeKey: String
    public var songId: String
    public var albumId: String
    public var index: Int

    public init(songId: String, albumId: String, index: Int) {
        self.compositeKey = "\(songId)|\(albumId)"
        self.songId = songId
        self.albumId = albumId
        self.index = index
    }
}

@Model
public final class AlbumArtistLink {
    @Attribute(.unique) public var compositeKey: String
    public var albumId: String
    public var artistId: String
    public var order: Int

    public init(albumId: String, artistId: String, order: Int) {
        self.compositeKey = "\(albumId)|\(artistId)"
        self.albumId = albumId
        self.artistId = artistId
        self.order = order
    }
}

@Model
public final class PlaylistSongEntry {
    @Attribute(.unique) public var id: String
    public var playlistId: String
    public var songId: String
    public var position: Int
    public var setVideoId: String?

    public init(id: String = UUID().uuidString, playlistId: String, songId: String, position: Int, setVideoId: String? = nil) {
        self.id = id
        self.playlistId = playlistId
        self.songId = songId
        self.position = position
        self.setVideoId = setVideoId
    }
}

@Model
public final class SearchHistoryEntry {
    @Attribute(.unique) public var query: String
    public var createdAt: Date

    public init(query: String, createdAt: Date = Date()) {
        self.query = query
        self.createdAt = createdAt
    }
}

@Model
public final class AudioFormatRecord {
    @Attribute(.unique) public var id: String
    public var itag: Int
    public var mimeType: String
    public var codecs: String
    public var bitrate: Int
    public var sampleRate: Int?
    public var contentLength: Int64
    public var loudnessDb: Double?
    public var perceptualLoudnessDb: Double?
    public var playbackUrl: String?
    public var bitsPerSample: Int?

    public init(
        id: String,
        itag: Int = 0,
        mimeType: String,
        codecs: String = "",
        bitrate: Int = 0,
        sampleRate: Int? = nil,
        contentLength: Int64 = 0,
        loudnessDb: Double? = nil,
        perceptualLoudnessDb: Double? = nil,
        playbackUrl: String? = nil,
        bitsPerSample: Int? = nil
    ) {
        self.id = id
        self.itag = itag
        self.mimeType = mimeType
        self.codecs = codecs
        self.bitrate = bitrate
        self.sampleRate = sampleRate
        self.contentLength = contentLength
        self.loudnessDb = loudnessDb
        self.perceptualLoudnessDb = perceptualLoudnessDb
        self.playbackUrl = playbackUrl
        self.bitsPerSample = bitsPerSample
    }
}

@Model
public final class LyricsRecord {
    @Attribute(.unique) public var id: String
    public var lyrics: String
    public var source: String
    public var updatedAt: Date

    public init(id: String, lyrics: String, source: String = "REMOTE", updatedAt: Date = Date()) {
        self.id = id
        self.lyrics = lyrics
        self.source = source
        self.updatedAt = updatedAt
    }
}

@Model
public final class PlaybackEvent {
    @Attribute(.unique) public var id: String
    public var songId: String
    public var timestamp: Date
    public var playTime: Int64

    public init(id: String = UUID().uuidString, songId: String, timestamp: Date = Date(), playTime: Int64) {
        self.id = id
        self.songId = songId
        self.timestamp = timestamp
        self.playTime = playTime
    }
}

@Model
public final class RelatedSongLink {
    @Attribute(.unique) public var compositeKey: String
    public var songId: String
    public var relatedSongId: String

    public init(songId: String, relatedSongId: String) {
        self.compositeKey = "\(songId)|\(relatedSongId)"
        self.songId = songId
        self.relatedSongId = relatedSongId
    }
}

@Model
public final class SetVideoIdRecord {
    @Attribute(.unique) public var videoId: String
    public var setVideoId: String

    public init(videoId: String, setVideoId: String) {
        self.videoId = videoId
        self.setVideoId = setVideoId
    }
}

@Model
public final class MonthlyPlayCount {
    @Attribute(.unique) public var compositeKey: String
    public var songId: String
    public var year: Int
    public var month: Int
    public var count: Int

    public init(songId: String, year: Int, month: Int, count: Int) {
        self.compositeKey = "\(songId)|\(year)|\(month)"
        self.songId = songId
        self.year = year
        self.month = month
        self.count = count
    }
}

@Model
public final class TagModel {
    @Attribute(.unique) public var id: String
    public var name: String
    public var colorHex: String
    public var createdAt: Date

    public init(id: String = UUID().uuidString, name: String, colorHex: String = "#FF6B6B", createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.createdAt = createdAt
    }
}

@Model
public final class PlaylistTagLink {
    @Attribute(.unique) public var compositeKey: String
    public var playlistId: String
    public var tagId: String
    public var createdAt: Date

    public init(playlistId: String, tagId: String, createdAt: Date = Date()) {
        self.compositeKey = "\(playlistId)|\(tagId)"
        self.playlistId = playlistId
        self.tagId = tagId
        self.createdAt = createdAt
    }
}

@Model
public final class LibraryTopMix {
    @Attribute(.unique) public var id: String
    public var title: String
    public var subtitle: String
    public var position: Int
    public var createdAt: Date

    public init(id: String, title: String, subtitle: String = "", position: Int = 0, createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.position = position
        self.createdAt = createdAt
    }
}

@Model
public final class LibraryTopMixEntry {
    @Attribute(.unique) public var compositeKey: String
    public var mixId: String
    public var songId: String
    public var position: Int

    public init(mixId: String, songId: String, position: Int) {
        self.compositeKey = "\(mixId)|\(position)"
        self.mixId = mixId
        self.songId = songId
        self.position = position
    }
}

@Model
public final class SpotifyMatchRecord {
    @Attribute(.unique) public var spotifyId: String
    public var youtubeId: String
    public var title: String
    public var artist: String
    public var matchScore: Double
    public var cachedAt: Date
    public var isManualOverride: Bool
    public var isrc: String?

    public init(
        spotifyId: String,
        youtubeId: String,
        title: String,
        artist: String,
        matchScore: Double,
        cachedAt: Date = Date(),
        isManualOverride: Bool = false,
        isrc: String? = nil
    ) {
        self.spotifyId = spotifyId
        self.youtubeId = youtubeId
        self.title = title
        self.artist = artist
        self.matchScore = matchScore
        self.cachedAt = cachedAt
        self.isManualOverride = isManualOverride
        self.isrc = isrc
    }
}

@Model
public final class TrackAnalysisRecord {
    @Attribute(.unique) public var trackId: String
    public var bpm: Double
    public var beatInterval: Double
    public var firstBeat: Double
    public var mixInTime: Double
    public var mixOutTime: Double
    public var contentEndTime: Double
    public var dynamicRangeDb: Double
    public var loudnessLufs: Double
    public var rawJson: String
    public var updatedAt: Date

    public init(
        trackId: String,
        bpm: Double = 0,
        beatInterval: Double = 0,
        firstBeat: Double = 0,
        mixInTime: Double = 0,
        mixOutTime: Double = 0,
        contentEndTime: Double = 0,
        dynamicRangeDb: Double = 0,
        loudnessLufs: Double = -14,
        rawJson: String = "",
        updatedAt: Date = Date()
    ) {
        self.trackId = trackId
        self.bpm = bpm
        self.beatInterval = beatInterval
        self.firstBeat = firstBeat
        self.mixInTime = mixInTime
        self.mixOutTime = mixOutTime
        self.contentEndTime = contentEndTime
        self.dynamicRangeDb = dynamicRangeDb
        self.loudnessLufs = loudnessLufs
        self.rawJson = rawJson
        self.updatedAt = updatedAt
    }
}
