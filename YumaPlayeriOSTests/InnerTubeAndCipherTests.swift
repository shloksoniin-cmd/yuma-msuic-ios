import Foundation
import InnerTube
import XCTest
import YumaCipher
import YumaCore
import YumaTransport

private final class MockHTTPClient: HTTPPerforming, @unchecked Sendable {
    var handler: (URLRequest) throws -> (Data, HTTPURLResponse)

    init(handler: @escaping (URLRequest) throws -> (Data, HTTPURLResponse)) {
        self.handler = handler
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try handler(request)
    }

    static func response(url: URL, status: Int = 200, headers: [String: String] = [:]) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!
    }
}

private final class MockCipherEngine: CipherEngine, @unchecked Sendable {
    func signatureTimestamp(videoId: String) async throws -> Int? { 20001 }
    func resolveStreamURL(videoId: String, signatureCipher: String) async throws -> URL {
        let base = URL(string: "https://example.googlevideo.com/videoplayback?itag=140&sig=DECIPHERED&n=old&expire=1999999999")!
        return try await transformNParameter(videoId: videoId, url: base)
    }
    func transformNParameter(videoId: String, url: URL) async throws -> URL {
        var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        var items = comps.queryItems ?? []
        if let idx = items.firstIndex(where: { $0.name == "n" }) {
            items[idx] = URLQueryItem(name: "n", value: "TRANSFORMED_N")
        }
        comps.queryItems = items
        return comps.url ?? url
    }
}

final class InnerTubeAndCipherTests: XCTestCase {
    func testSAPISIDHASHPrecedenceAndFormat() {
        let state = PlaybackAuthState(
            cookie: "APISID=fallback; __Secure-1PAPISID=p1; SAPISID=primary123",
            visitorData: "Cgt12345678901234567890",
            dataSyncId: "delegated||extra"
        )
        XCTAssertEqual(state.loginCookieValue, "primary123")
        XCTAssertEqual(state.delegatedSessionId, "delegated")
        XCTAssertTrue(state.hasPlaybackLoginContext)

        let expectedHash = YumaCrypto.sha1Hex("1700000000 primary123 https://music.youtube.com")
        XCTAssertEqual(
            state.sapisidHashHeader(origin: "https://music.youtube.com", timestampSeconds: 1_700_000_000),
            "SAPISIDHASH 1700000000_\(expectedHash)"
        )
        XCTAssertEqual(state.fingerprint.count, 40)
    }

    func testVisitorDataExtractionFromSwJsData() {
        let raw = ")]}'\n[[[\"foo\",null,[\"CgtAbCdEfGhIjKlMnOpQrStUvWxYz012345\"]]]]"
        XCTAssertEqual(VisitorDataExtractor.extract(fromSwJsData: raw), "CgtAbCdEfGhIjKlMnOpQrStUvWxYz012345")
    }

    func testPlayerParsingExtractsPerceptualLoudnessAndPrefersAAC() throws {
        let json = """
        {
          "playabilityStatus": { "status": "OK" },
          "videoDetails": {
            "videoId": "dQw4w9WgXcQ",
            "title": "Sample Song",
            "author": "Sample Artist",
            "lengthSeconds": "212",
            "thumbnail": { "thumbnails": [{ "url": "//i.ytimg.com/vi/abc/hqdefault.jpg" }] }
          },
          "playerConfig": {
            "audioConfig": { "loudnessDb": -5.2, "perceptualLoudnessDb": -6.8 }
          },
          "streamingData": {
            "expiresInSeconds": "21540",
            "adaptiveFormats": [
              {
                "itag": 251,
                "url": "https://example.googlevideo.com/audio?itag=251",
                "mimeType": "audio/webm; codecs=\\"opus\\"",
                "bitrate": 160000,
                "audioSampleRate": "48000"
              },
              {
                "itag": 140,
                "url": "https://example.googlevideo.com/audio?itag=140",
                "mimeType": "audio/mp4; codecs=\\"mp4a.40.2\\"",
                "bitrate": 129000,
                "audioSampleRate": "44100"
              }
            ]
          }
        }
        """
        let payload = try InnerTubeParsers.parsePlayerResponse(data: Data(json.utf8))
        XCTAssertEqual(payload.videoId, "dQw4w9WgXcQ")
        XCTAssertEqual(payload.perceptualLoudnessDb, -6.8)
        XCTAssertEqual(payload.artworkURL?.absoluteString, "https://i.ytimg.com/vi/abc/hqdefault.jpg")

        let preferredAAC = InnerTubeParsers.selectBestAudioFormat(from: payload, preferAAC: true)
        XCTAssertEqual(preferredAAC?.itag, 140)
        XCTAssertEqual(preferredAAC?.codecs, "mp4a.40.2")

        let highestOverall = InnerTubeParsers.selectBestAudioFormat(from: payload, preferAAC: false)
        XCTAssertEqual(highestOverall?.itag, 251)
        XCTAssertEqual(highestOverall?.codecs, "opus")
    }

    func testNextRadioParsingExtractsQueueAndAutomix() throws {
        let json = """
        {
          "contents": {
            "singleColumnMusicWatchNextResultsRenderer": {
              "tabbedRenderer": {
                "watchNextTabbedResultsRenderer": {
                  "tabs": [{
                    "tabRenderer": {
                      "content": {
                        "musicQueueRenderer": {
                          "header": { "musicQueueHeaderRenderer": { "subtitle": { "runs": [{ "text": "Radio Mix" }] } } },
                          "content": {
                            "playlistPanelRenderer": {
                              "contents": [
                                {
                                  "playlistPanelVideoRenderer": {
                                    "videoId": "vid12345678",
                                    "selected": true,
                                    "title": { "runs": [{ "text": "Track One" }] },
                                    "longBylineText": { "runs": [{ "text": "Artist A" }, { "text": " • " }, { "text": "Album A" }] },
                                    "lengthText": { "runs": [{ "text": "3:45" }] },
                                    "thumbnail": { "thumbnails": [{ "url": "https://img.example/1.jpg" }] }
                                  }
                                },
                                {
                                  "automixPreviewVideoRenderer": {
                                    "content": {
                                      "automixPlaylistVideoRenderer": {
                                        "navigationEndpoint": {
                                          "watchPlaylistEndpoint": { "playlistId": "RDAMVMvid12345678", "params": "wAEB" }
                                        }
                                      }
                                    }
                                  }
                                }
                              ]
                            }
                          }
                        }
                      }
                    }
                  }]
                }
              }
            }
          }
        }
        """
        let result = try InnerTubeParsers.parseNextResponse(data: Data(json.utf8))
        XCTAssertEqual(result.title, "Radio Mix")
        XCTAssertEqual(result.currentIndex, 0)
        XCTAssertEqual(result.items.first?.id, "vid12345678")
        XCTAssertEqual(result.items.first?.durationSeconds, 225)
        XCTAssertEqual(result.automixPlaylistId, "RDAMVMvid12345678")
    }

    func testJavaScriptPlanCompilerAndJSCoreExecution() throws {
        let sampleJS = """
        var _yt_player={signatureTimestamp:20123};
        var ab={flip:function(a){a.reverse()}};
        function sigFn(a){a=a.split("");ab.flip(a);return a.join("");}
        c&&(c=sigFn(decodeURIComponent(c)));
        """
        let script = RawPlayerScript(
            playerId: "abc123",
            source: sampleJS,
            url: "https://www.youtube.com/s/player/abc123/player_es6.vflset/en_US/base.js",
            sha256: YumaCrypto.sha256Hex(sampleJS)
        )
        let plan = JavaScriptPlanCompiler.compile(script: script)
        XCTAssertEqual(plan.signatureTimestamp, 20123)
        XCTAssertEqual(plan.signatureFunction, "sigFn")
        let program = try XCTUnwrap(plan.signatureProgram)
        let output = try JSCoreCipherEngine.evaluateJS(program: program, functionName: "sigFn", argument: "hello")
        XCTAssertEqual(output, "olleh")
    }

    func testInnerTubeResolveStreamUsesAACAndCipher() async throws {
        let playerJSON = """
        {
          "playabilityStatus": { "status": "OK" },
          "videoDetails": { "videoId": "abc12345678", "title": "Song", "author": "Artist", "lengthSeconds": "180" },
          "playerConfig": { "audioConfig": { "perceptualLoudnessDb": -4.0 } },
          "streamingData": {
            "expiresInSeconds": "3600",
            "adaptiveFormats": [
              {
                "itag": 140,
                "signatureCipher": "s=enc&sp=sig&url=https%3A%2F%2Fexample.googlevideo.com%2Fvideoplayback%3Fn%3Dold",
                "mimeType": "audio/mp4; codecs=\\"mp4a.40.2\\"",
                "bitrate": 128000,
                "audioSampleRate": "44100"
              }
            ]
          }
        }
        """
        let mock = MockHTTPClient { request in
            (Data(playerJSON.utf8), MockHTTPClient.response(url: request.url!))
        }
        let service = InnerTubeService(http: mock, cipherEngine: MockCipherEngine())
        let stream = try await service.resolveStream(videoId: "abc12345678", preferAAC: true)
        XCTAssertEqual(stream.source, .ytMusic)
        XCTAssertTrue(stream.mimeType.contains("audio/mp4"))
        XCTAssertEqual(stream.perceptualLoudnessDb, -4.0)
        XCTAssertTrue(stream.url.absoluteString.contains("sig=DECIPHERED"))
        XCTAssertTrue(stream.url.absoluteString.contains("n=TRANSFORMED_N"))
    }

    func testFlacHeaderParser24Bit96kHz() {
        var bytes = [UInt8](repeating: 0, count: 42)
        bytes[0] = 0x66; bytes[1] = 0x4C; bytes[2] = 0x61; bytes[3] = 0x43 // "fLaC"
        bytes[4] = 0x80 // last metadata block = true, type = 0 (STREAMINFO)
        // Sample rate 96000 = 0x17700 -> bytes[18]=0x17, bytes[19]=0x70, bytes[20] upper nibble=0x0
        bytes[18] = 0x17
        bytes[19] = 0x70
        // Channels = 2 -> (2 - 1) = 1 -> bits 3..1 = 0b0010 = 0x02
        // Bits per sample = 24 -> (24 - 1) = 23 = 0x17 -> bit 0 of byte 20 = 1, upper nibble of byte 21 = 0x7
        bytes[20] = 0x03
        bytes[21] = 0x70
        let info = FlacHeaderParser.parse(head: Data(bytes))
        XCTAssertEqual(info, FlacStreamInfo(sampleRate: 96_000, channels: 2, bitsPerSample: 24))
    }
}
