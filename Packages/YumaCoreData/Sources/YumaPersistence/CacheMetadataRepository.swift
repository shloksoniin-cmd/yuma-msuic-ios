import Foundation
import SwiftData

@MainActor
public final class CacheMetadataRepository {
    private let context: ModelContext

    public init(context: ModelContext) {
        self.context = context
    }

    public func upsertFormat(_ record: AudioFormatRecord) throws {
        let id = record.id
        var desc = FetchDescriptor<AudioFormatRecord>(predicate: #Predicate { $0.id == id })
        desc.fetchLimit = 1
        if let existing = try context.fetch(desc).first {
            existing.itag = record.itag
            existing.mimeType = record.mimeType
            existing.codecs = record.codecs
            existing.bitrate = record.bitrate
            existing.sampleRate = record.sampleRate
            existing.contentLength = record.contentLength
            existing.loudnessDb = record.loudnessDb
            existing.perceptualLoudnessDb = record.perceptualLoudnessDb
            existing.playbackUrl = record.playbackUrl
            existing.bitsPerSample = record.bitsPerSample
        } else {
            context.insert(record)
        }
        try context.save()
    }

    public func format(id: String) throws -> AudioFormatRecord? {
        var desc = FetchDescriptor<AudioFormatRecord>(predicate: #Predicate { $0.id == id })
        desc.fetchLimit = 1
        return try context.fetch(desc).first
    }

    public func upsertLyrics(_ record: LyricsRecord) throws {
        let id = record.id
        var desc = FetchDescriptor<LyricsRecord>(predicate: #Predicate { $0.id == id })
        desc.fetchLimit = 1
        if let existing = try context.fetch(desc).first {
            existing.lyrics = record.lyrics
            existing.source = record.source
            existing.updatedAt = record.updatedAt
        } else {
            context.insert(record)
        }
        try context.save()
    }

    public func lyrics(songId: String) throws -> LyricsRecord? {
        var desc = FetchDescriptor<LyricsRecord>(predicate: #Predicate { $0.id == songId })
        desc.fetchLimit = 1
        return try context.fetch(desc).first
    }

    public func upsertSpotifyMatch(_ record: SpotifyMatchRecord) throws {
        let id = record.spotifyId
        var desc = FetchDescriptor<SpotifyMatchRecord>(predicate: #Predicate { $0.spotifyId == id })
        desc.fetchLimit = 1
        if let existing = try context.fetch(desc).first {
            existing.youtubeId = record.youtubeId
            existing.title = record.title
            existing.artist = record.artist
            existing.matchScore = record.matchScore
            existing.cachedAt = record.cachedAt
            existing.isManualOverride = record.isManualOverride
            existing.isrc = record.isrc
        } else {
            context.insert(record)
        }
        try context.save()
    }

    public func spotifyMatch(spotifyId: String) throws -> SpotifyMatchRecord? {
        var desc = FetchDescriptor<SpotifyMatchRecord>(predicate: #Predicate { $0.spotifyId == spotifyId })
        desc.fetchLimit = 1
        return try context.fetch(desc).first
    }

    public func upsertTrackAnalysis(_ record: TrackAnalysisRecord) throws {
        let id = record.trackId
        var desc = FetchDescriptor<TrackAnalysisRecord>(predicate: #Predicate { $0.trackId == id })
        desc.fetchLimit = 1
        if let existing = try context.fetch(desc).first {
            existing.bpm = record.bpm
            existing.beatInterval = record.beatInterval
            existing.firstBeat = record.firstBeat
            existing.mixInTime = record.mixInTime
            existing.mixOutTime = record.mixOutTime
            existing.contentEndTime = record.contentEndTime
            existing.dynamicRangeDb = record.dynamicRangeDb
            existing.loudnessLufs = record.loudnessLufs
            existing.rawJson = record.rawJson
            existing.updatedAt = record.updatedAt
        } else {
            context.insert(record)
        }
        try context.save()
    }

    public func trackAnalysis(trackId: String) throws -> TrackAnalysisRecord? {
        var desc = FetchDescriptor<TrackAnalysisRecord>(predicate: #Predicate { $0.trackId == trackId })
        desc.fetchLimit = 1
        return try context.fetch(desc).first
    }
}
