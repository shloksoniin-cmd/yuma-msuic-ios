import Foundation
import SwiftData
import XCTest
import YumaCore
import YumaPersistence
import YumaPreferences

@MainActor
final class PersistenceAndKeychainTests: XCTestCase {
    func testSongPlaylistAndCatalogRepositories() throws {
        let container = try YumaModelContainerFactory.makeInMemoryContainer()
        let context = container.mainContext

        let songs = SongRepository(context: context)
        let playlists = PlaylistRepository(context: context)
        let catalog = LibraryCatalogRepository(context: context)

        try songs.upsert(SongModel(id: "s1", title: "Midnight City", duration: 243, isLocal: false))
        try songs.upsert(SongModel(id: "s2", title: "Wait", duration: 343, isLocal: true))
        try songs.setLiked(id: "s1", liked: true, likedYtm: true, likedSpotify: false)
        try songs.incrementPlayTime(id: "s1", byMs: 120_000)

        XCTAssertEqual(try songs.likedSongs().map(\.id), ["s1"])
        XCTAssertEqual(try songs.localSongs().map(\.id), ["s2"])
        XCTAssertEqual(try songs.search(query: "midnight").count, 1)

        // Duplicate browseId protection
        try playlists.upsert(PlaylistModel(id: "p1", name: "Favorites", browseId: "VL_FAV"))
        try playlists.upsert(PlaylistModel(id: "p2", name: "Favorites Renamed", browseId: "VL_FAV"))
        let allPlaylists = try playlists.allPlaylists()
        XCTAssertEqual(allPlaylists.count, 1)
        XCTAssertEqual(allPlaylists[0].name, "Favorites Renamed")

        // Ordering & move
        try playlists.appendSong(playlistId: "p1", songId: "s1")
        try playlists.appendSong(playlistId: "p1", songId: "s2")
        try playlists.moveSong(playlistId: "p1", fromIndex: 1, toIndex: 0)
        XCTAssertEqual(try playlists.entries(for: "p1").map(\.songId), ["s2", "s1"])

        // Links, tags, top mix
        try catalog.upsertArtist(ArtistModel(id: "a1", name: "M83"))
        try catalog.upsertAlbum(AlbumModel(id: "al1", title: "Hurry Up, We're Dreaming"))
        try catalog.linkSongToArtist(songId: "s1", artistId: "a1", position: 0)
        try catalog.linkSongToAlbum(songId: "s1", albumId: "al1", index: 0)
        try catalog.linkAlbumToArtist(albumId: "al1", artistId: "a1", order: 0)
        try catalog.addRelatedSong(songId: "s1", relatedSongId: "s2")
        try catalog.setVideoId(videoId: "s1", setVideoId: "set_1")
        try catalog.upsertTag(TagModel(id: "tag1", name: "Night"))
        try catalog.attachTag(playlistId: "p1", tagId: "tag1")
        try catalog.upsertTopMix(LibraryTopMix(id: "m1", title: "Top Mix"), songIds: ["s1", "s2"])
        XCTAssertEqual(try catalog.artistLinks(for: "s1").count, 1)
        XCTAssertEqual(try catalog.topMixEntries(for: "m1").map(\.songId), ["s1", "s2"])
    }

    func testHistoryAndCacheMetadataRepositories() throws {
        let container = try YumaModelContainerFactory.makeInMemoryContainer()
        let context = container.mainContext

        let songs = SongRepository(context: context)
        let history = HistoryAndAnalyticsRepository(context: context)
        let cache = CacheMetadataRepository(context: context)

        try songs.upsert(SongModel(id: "s1", title: "Track One", duration: 200))
        try songs.incrementPlayTime(id: "s1", byMs: 500_000)
        let oldDate = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 1, day: 15))!
        try history.recordPlay(songId: "s1", playTimeMs: 200_000, at: oldDate)
        try history.recordPlay(songId: "s1", playTimeMs: 200_000, at: oldDate)
        try history.addSearchQuery("M83")

        XCTAssertEqual(try history.playCount(songId: "s1", year: 2026, month: 1), 2)
        XCTAssertEqual(try history.recentSearchQueries().first?.query, "M83")
        XCTAssertEqual(try history.quickPicks().map(\.id), ["s1"])
        XCTAssertEqual(try history.forgottenFavorites(olderThanDays: 30, now: Date()).map(\.id), ["s1"])

        try cache.upsertFormat(AudioFormatRecord(id: StreamCacheKey.formatRecordId(mediaId: "s1", source: .flac), mimeType: "audio/flac", bitrate: 2_304_000, sampleRate: 96_000, bitsPerSample: 24))
        try cache.upsertLyrics(LyricsRecord(id: "s1", lyrics: "[00:00.00]Hello"))
        try cache.upsertSpotifyMatch(SpotifyMatchRecord(spotifyId: "sp1", youtubeId: "s1", title: "Track One", artist: "Artist", matchScore: 0.99))
        try cache.upsertTrackAnalysis(TrackAnalysisRecord(trackId: "s1", bpm: 120.0))

        XCTAssertEqual(try cache.format(id: "s1_FLAC")?.bitsPerSample, 24)
        XCTAssertNotNil(try cache.lyrics(songId: "s1"))
        XCTAssertEqual(try cache.spotifyMatch(spotifyId: "sp1")?.youtubeId, "s1")
        XCTAssertEqual(try cache.trackAnalysis(trackId: "s1")?.bpm, 120.0)
    }

    func testMixSortDescendingKeyDoesNotCollideWithAlbumSort() {
        let suiteName = "yuma.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs = AppPreferences(defaults: defaults)
        prefs.albumSortDescending = true
        prefs.mixSortDescending = false

        XCTAssertNotEqual(PreferenceKeys.mixSortDescending, PreferenceKeys.albumSortDescending)
        XCTAssertTrue(defaults.bool(forKey: PreferenceKeys.albumSortDescending))
        XCTAssertFalse(defaults.bool(forKey: PreferenceKeys.mixSortDescending))
    }

    func testStreamCacheKeyIsStrictlySourceScoped() {
        XCTAssertEqual(StreamCacheKey.make(mediaId: "abc", source: .ytMusic), "stream_v2_YT_MUSIC_abc")
        XCTAssertEqual(StreamCacheKey.make(mediaId: "abc", source: .flac), "stream_v2_FLAC_abc")
        XCTAssertNotEqual(
            StreamCacheKey.make(mediaId: "abc", source: .ytMusic),
            StreamCacheKey.make(mediaId: "abc", source: .flac)
        )
    }
}
