import FlacCore
import Foundation
import InnerTube
import SpotifyCore
import XCTest
import YumaCore
import YumaTransport

private final class StubInnerTube: InnerTubeServicing, @unchecked Sendable {
    let aacURL = URL(string: "https://aac.example/stream.m4a")!
    func search(query: String) async throws -> [TrackSummary] {
        [TrackSummary(id: "yt_match_1", title: "Midnight City", artist: "M83", durationSeconds: 243, source: .ytMusic)]
    }
    func resolveStream(videoId: String, preferAAC: Bool) async throws -> ResolvedStream {
        ResolvedStream(url: aacURL, source: .ytMusic, mimeType: "audio/mp4; codecs=\"mp4a.40.2\"", bitrate: 128_000, origin: "innertube:stub")
    }
}

private final class StubFlacProvider: FlacStreamProvider, @unchecked Sendable {
    let providerID: FlacProviderID
    let result: ResolvedStream?
    let delayMs: UInt64

    init(id: FlacProviderID, result: ResolvedStream?, delayMs: UInt64 = 0) {
        self.providerID = id
        self.result = result
        self.delayMs = delayMs
    }

    func resolve(title: String, artist: String, isrc: String?, quality: FlacQuality) async throws -> ResolvedStream? {
        if delayMs > 0 {
            try? await Task.sleep(nanoseconds: delayMs * 1_000_000)
        }
        return result
    }
}

final class SpotifyAndFlacTests: XCTestCase {
    func testProtobufRoundTrip() throws {
        var writer = ProtobufWriter()
        writer.writeVarint(fieldNumber: 1, value: 111)
        writer.writeString(fieldNumber: 2, value: "yuma@example.com")
        writer.writeMessage(fieldNumber: 3) { inner in
            inner.writeInt(fieldNumber: 1, value: 42)
        }
        let fields = try ProtobufReader.parseFields(from: writer.data)
        XCTAssertEqual(fields.count, 3)
        XCTAssertEqual(fields[0].intValue, 111)
        XCTAssertEqual(fields[1].stringValue, "yuma@example.com")
        let innerData = try XCTUnwrap(fields[2].dataValue)
        let innerFields = try ProtobufReader.parseFields(from: innerData)
        XCTAssertEqual(innerFields[0].intValue, 42)
    }

    func testSpotifyHashcashTrailingZeroBits() throws {
        let prefix = Data([0xDE, 0xAD, 0xBE, 0xEF, 0x01, 0x02])
        let bits = 6
        let suffix = try SpotifyHashcash.solve(context: Data("ctx".utf8), prefix: prefix, bits: bits, timeoutSeconds: 5)
        XCTAssertEqual(suffix.count, 16)
        XCTAssertTrue(SpotifyHashcash.verify(context: Data("ctx".utf8), prefix: prefix, suffix: suffix, bits: bits))
    }

    func testSpotifyTotpRFC4648CodeGeneration() {
        let code1 = SpotifyTotpGenerator.generateCode(base32Secret: "JBSWY3DPEHPK3PXP", unixSeconds: 1_700_000_000)
        let code2 = SpotifyTotpGenerator.generateCode(base32Secret: "JBSWY3DPEHPK3PXP", unixSeconds: 1_700_000_010)
        XCTAssertEqual(code1?.count, 6)
        XCTAssertEqual(code1, code2) // Same 30s time step
    }

    func testSpotifyPersistedHashesAndMadeForYouParsing() throws {
        XCTAssertEqual(SpotifyPersistedOperation.allCases.count, 15)
        XCTAssertEqual(
            SpotifyPersistedOperation.home.sha256Hash,
            "e8cedfc1aa7cc8bad7a83a3f39456164fbca7eb92dd626640a5910991ec898c0"
        )
        let json = """
        {
          "data": {
            "home": {
              "sectionContainer": {
                "sections": {
                  "items": [{
                    "data": { "title": { "transformedLabel": "Made For You" } },
                    "sectionItems": {
                      "items": [{
                        "content": {
                          "__typename": "PlaylistResponseWrapper",
                          "data": {
                            "uri": "spotify:playlist:37i9dQZF1DX0XUsuxWHRQd",
                            "name": "Discover Weekly",
                            "ownerV2": { "data": { "name": "Spotify", "uri": "spotify:user:spotify" } },
                            "content": { "totalCount": 30 },
                            "images": { "items": [{ "sources": [{ "url": "https://i.scdn.co/image/abc", "width": 640 }] }] }
                          }
                        }
                      }]
                    }
                  }]
                }
              }
            }
          }
        }
        """
        let sections = try SpotifyParsers.parseHomePlaylists(data: Data(json.utf8))
        XCTAssertEqual(sections.count, 1)
        XCTAssertEqual(sections[0].playlists.first?.name, "Discover Weekly")
        XCTAssertEqual(sections[0].playlists.first?.isMadeForYou, true)
    }

    func testQobuzSignerFormatIDAndExpiry() {
        XCTAssertEqual(QobuzFormatID.from(quality: .cd), 6)
        XCTAssertEqual(QobuzFormatID.from(quality: .hiRes), 7)
        XCTAssertEqual(QobuzFormatID.from(quality: .max), 27)

        let sig = QobuzSigner.signGetFileURL(timestampSeconds: 1_700_000_000, trackId: 12345, formatId: 27, appSecret: "sec")
        let expected = YumaCrypto.md5Hex("trackgetFileUrlformat_id27intentstreamtrack_id123451700000000sec")
        XCTAssertEqual(sig, expected)

        let url = URL(string: "https://streaming.qobuz.com/file?etsp=1800000000&sig=abc")!
        XCTAssertEqual(QobuzSigner.parseExpiry(from: url), Date(timeIntervalSince1970: 1_800_000_000))
    }

    func testMonochromeStreamerAndRelaySearchParsing() {
        let streamerJSON = """
        {
          "tracks": [
            { "trackId": "101", "title": "Song A", "artistNames": ["Artist 1", "Artist 2"], "duration": 200, "playable": true },
            { "trackId": "102", "title": "Blocked", "artistNames": ["Artist"], "duration": 200, "playable": false }
          ]
        }
        """
        let streamerItems = MonochromeStreamProvider.parseSearchResponse(data: Data(streamerJSON.utf8), kind: .streamer)
        XCTAssertEqual(streamerItems.count, 1)
        XCTAssertEqual(streamerItems[0].artist, "Artist 1, Artist 2")

        let relayJSON = """
        {
          "data": [
            { "id": "202", "title": "Song B", "artist": "One&Two", "duration": 195000 }
          ]
        }
        """
        let relayItems = MonochromeStreamProvider.parseSearchResponse(data: Data(relayJSON.utf8), kind: .relay)
        XCTAssertEqual(relayItems.count, 1)
        XCTAssertEqual(relayItems[0].artist, "One, Two")
        XCTAssertEqual(relayItems[0].durationSeconds, 195)
    }

    func testFlacRegistryParallelPriorityAndAACFallback() async throws {
        let qobuzStream = ResolvedStream(
            url: URL(string: "https://qobuz.example/track.flac")!,
            source: .flac,
            mimeType: "audio/flac",
            bitrate: 2_304_000,
            sampleRate: 96_000,
            bitsPerSample: 24,
            origin: "qbdlx"
        )
        let registry = FlacStreamRegistry(providers: [
            StubFlacProvider(id: .monochrome, result: nil, delayMs: 20),
            StubFlacProvider(id: .qobuz, result: qobuzStream, delayMs: 5)
        ])
        let coordinator = AudioStreamCoordinator(flacRegistry: registry, innerTube: StubInnerTube())
        let track = TrackSummary(id: "t1", title: "Midnight City", artist: "M83", source: .flac)

        let flacHit = try await coordinator.resolve(track: track, preferredSource: .flac, quality: .hiRes)
        XCTAssertEqual(flacHit.origin, "qbdlx")

        // When all lossless providers miss, automatically falls back to InnerTube AAC/M4A.
        let emptyRegistry = FlacStreamRegistry(providers: [StubFlacProvider(id: .monochrome, result: nil)])
        let fallbackCoord = AudioStreamCoordinator(flacRegistry: emptyRegistry, innerTube: StubInnerTube())
        let fallbackTrack = TrackSummary(id: "t2", title: "Other Song", artist: "Artist", source: .flac)
        let aacFallback = try await fallbackCoord.resolve(track: fallbackTrack, preferredSource: .flac, quality: .hiRes)
        XCTAssertEqual(aacFallback.source, .ytMusic)
        XCTAssertTrue(aacFallback.mimeType.contains("audio/mp4"))
    }
}
