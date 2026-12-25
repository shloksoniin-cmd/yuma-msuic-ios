import Foundation
import XCTest
import YumaAudioDSP
import YumaAudioEngine
import YumaCore
import YumaTransport

final class AudioEngineAndQueueTests: XCTestCase {
    // MARK: - 10-Band EQ & Presets

    func testBuiltInEQPresetsAndClamping() {
        XCTAssertEqual(EQConstants.standardFrequenciesHz.count, 10)
        XCTAssertEqual(EQPreset.builtInPresets.count, 8)
        for preset in EQPreset.builtInPresets {
            XCTAssertEqual(preset.bandGainsDb.count, 10)
            XCTAssertTrue((EQConstants.minGainDb...EQConstants.maxGainDb).contains(preset.preampDb))
            for gain in preset.bandGainsDb {
                XCTAssertTrue(gain.isFinite)
                XCTAssertTrue((EQConstants.minGainDb...EQConstants.maxGainDb).contains(gain))
            }
        }

        let custom = EQPreset.custom(name: "Extreme Bass", preampDb: -20, bandGainsDb: [30, 15, -18, 0])
        XCTAssertTrue(custom.isCustom)
        XCTAssertEqual(custom.preampDb, EQConstants.minGainDb)
        XCTAssertEqual(custom.bandGainsDb[0], EQConstants.maxGainDb)
        XCTAssertEqual(custom.bandGainsDb[2], EQConstants.minGainDb)
        XCTAssertEqual(custom.bandGainsDb.count, 10)
        XCTAssertEqual(custom.bandGainsDb[9], 0)

        let bw = EQConstants.bandwidthOctaves(fromQ: 1.41)
        XCTAssertEqual(bw, 1.003, accuracy: 0.02)
    }

    // MARK: - PeakLimiterDSP

    func testPeakLimiterClampsHotSignalAndPassesQuietSignal() {
        let limiter = PeakLimiterDSP(sampleRate: 48_000, channelCount: 2)
        // Hot +6 dB burst (amplitude 2.0) must never exceed ceiling 1.0 or emit NaN.
        var hot = Array(repeating: Float(2.0), count: 2_000)
        limiter.processInterleaved(&hot)
        XCTAssertTrue(hot.allSatisfy { $0.isFinite && abs($0) <= 1.0001 })

        limiter.reset()
        var quiet = [Float](repeating: 0.25, count: 1_000)
        limiter.processInterleaved(&quiet)
        // After lookahead delay fills, quiet signal passes untouched at 0.25.
        XCTAssertEqual(quiet.last ?? 0, 0.25, accuracy: 0.001)
    }

    // MARK: - Loudness Normalization

    func testPerceptualLoudnessNormalizationMath() {
        XCTAssertEqual(NormalizationMath.linearGain(fromPerceptualLoudnessDb: nil), 1.0, accuracy: 0.0001)
        XCTAssertEqual(NormalizationMath.linearGain(fromPerceptualLoudnessDb: 0.0), 1.0, accuracy: 0.0001)
        XCTAssertEqual(NormalizationMath.linearGain(fromPerceptualLoudnessDb: -6.0), 1.414, accuracy: 0.005)
        XCTAssertEqual(NormalizationMath.linearGain(fromPerceptualLoudnessDb: 20.0), 0.25, accuracy: 0.0001)
        XCTAssertEqual(NormalizationMath.linearGain(fromPerceptualLoudnessDb: .nan), 1.0, accuracy: 0.0001)
    }

    // MARK: - Crossfade Math

    func testEqualPowerCrossfadePreservesEnergy() {
        for step in 0...20 {
            let p = Float(step) / 20.0
            let rise = CrossfadeMath.equalPowerRise(p)
            let fall = CrossfadeMath.equalPowerFall(p)
            XCTAssertEqual(rise * rise + fall * fall, 1.0, accuracy: 0.001)
        }
        XCTAssertEqual(CrossfadeMath.outgoingLowPassHz(0.0), 20_000.0, accuracy: 0.1)
        XCTAssertEqual(CrossfadeMath.outgoingLowPassHz(1.0), 1_000.0, accuracy: 0.1)
        XCTAssertEqual(CrossfadeMath.bassSwapIncomingLinear(0.45), 0.0, accuracy: 0.0001)
        XCTAssertEqual(CrossfadeMath.bassSwapIncomingLinear(0.55), 1.0, accuracy: 0.0001)
    }

    // MARK: - Dolby Atmos Routing & Badges

    @MainActor
    func testSpatialPassthroughBadgeAndStateTransitions() {
        let router = SpatialPassthroughRouter()
        router.setPreviewBadge(.dolbyAtmos)
        XCTAssertEqual(router.activeRoute, .avPlayerSpatialPassthrough)
        XCTAssertEqual(router.activeSignalBadge, .dolbyAtmos)
        XCTAssertTrue(router.isSpatialAtmosActive)

        router.setPreviewBadge(.hiResLossless)
        XCTAssertEqual(router.activeRoute, .avAudioEngineStereo)
        XCTAssertEqual(router.activeSignalBadge, .hiResLossless)
        XCTAssertFalse(router.isSpatialAtmosActive)

        let stereoInspection = AudioFormatInspection(
            route: .avAudioEngineStereo,
            badge: .lossless,
            formatSubType: 0,
            channelCount: 2,
            sampleRate: 44_100,
            isDolbyAtmos: false
        )
        let hiResStream = ResolvedStream(
            url: URL(string: "https://flac.example/hi.flac")!,
            source: .flac,
            mimeType: "audio/flac",
            bitrate: 2_304_000,
            sampleRate: 96_000,
            bitsPerSample: 24,
            origin: "qbdlx"
        )
        XCTAssertEqual(
            SpatialPassthroughRouter.resolveDisplayBadge(inspection: stereoInspection, streamHint: hiResStream),
            .hiResLossless
        )
        let atmosInspection = AudioFormatInspection(
            route: .avPlayerSpatialPassthrough,
            badge: .dolbyAtmos,
            formatSubType: 0x65632B33,
            channelCount: 6,
            sampleRate: 48_000,
            isDolbyAtmos: true
        )
        // Spatial Atmos badge always wins over stereo stream hints.
        XCTAssertEqual(
            SpatialPassthroughRouter.resolveDisplayBadge(inspection: atmosInspection, streamHint: hiResStream),
            .dolbyAtmos
        )
    }

    // MARK: - Playback Queue

    func testPlaybackQueuePlayNextShuffleAndRepeat() {
        let t1 = TrackSummary(id: "1", title: "One", artist: "A")
        let t2 = TrackSummary(id: "2", title: "Two", artist: "A")
        let t3 = TrackSummary(id: "3", title: "Three", artist: "A")
        let t4 = TrackSummary(id: "4", title: "Four", artist: "A")

        var queue = PlaybackQueue(items: [t1, t2, t3], startIndex: 0)
        XCTAssertEqual(queue.peekNextTrack()?.id, "2")

        queue.playNext(t4)
        XCTAssertEqual(queue.items.map(\.id), ["1", "4", "2", "3"])
        XCTAssertEqual(queue.peekNextTrack()?.id, "4")

        queue.move(from: 3, to: 1)
        XCTAssertEqual(queue.items.map(\.id), ["1", "3", "4", "2"])

        queue.repeatMode = .one
        XCTAssertNil(queue.peekNextTrack())
        XCTAssertEqual(queue.nextIndex(), 0)

        queue.repeatMode = .all
        queue.jump(to: 3)
        XCTAssertEqual(queue.nextIndex(), 0)

        queue.setShuffle(true)
        XCTAssertEqual(queue.currentIndex, 0)
        XCTAssertEqual(queue.currentTrack?.id, "2")
        queue.setShuffle(false)
        XCTAssertEqual(queue.currentTrack?.id, "2")
    }

    // MARK: - Source-Scoped Disk Cache

    func testStreamDiskCacheSeparatesSourcesAndEvictsLRU() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("yuma_cache_test_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let flacBytes = Data([0x66, 0x4C, 0x61, 0x43, 0x80, 0x00, 0x00, 0x22]) + Data(repeating: 0x01, count: 64)
        let aacBytes = Data(repeating: 0x02, count: 64)
        let stubHTTP = CacheStubHTTP(responses: [
            "https://test.example/a.flac": flacBytes,
            "https://test.example/a.m4a": aacBytes
        ])
        let cache = StreamDiskCacheManager(baseDirectory: tempDir, maxStreamsMB: 10, http: stubHTTP)

        let flacURL = try await cache.fetchAndCache(
            mediaId: "track1",
            stream: ResolvedStream(url: URL(string: "https://test.example/a.flac")!, source: .flac, mimeType: "audio/flac", bitrate: 1_411_000, origin: "mono")
        )
        let aacURL = try await cache.fetchAndCache(
            mediaId: "track1",
            stream: ResolvedStream(url: URL(string: "https://test.example/a.m4a")!, source: .ytMusic, mimeType: "audio/mp4", bitrate: 128_000, origin: "yt")
        )
        XCTAssertNotEqual(flacURL.lastPathComponent, aacURL.lastPathComponent)
        XCTAssertTrue(flacURL.lastPathComponent.hasPrefix(StreamCacheKey.flacPrefix))
        XCTAssertTrue(aacURL.lastPathComponent.hasPrefix(StreamCacheKey.ytPrefix))

        await cache.evict(mediaId: "track1")
        let flacAfter = await cache.cachedFileURL(mediaId: "track1", source: .flac)
        let aacAfter = await cache.cachedFileURL(mediaId: "track1", source: .ytMusic)
        XCTAssertNil(flacAfter)
        XCTAssertNil(aacAfter)
    }

    // MARK: - Stall Recovery

    func testStallRecoveryBudgetAndSingleRetryPerTrack() {
        let engine = StallRecoveryEngine()
        let err403 = HTTPClientError.httpStatus(code: 403, body: "", retryAfterSeconds: nil)

        XCTAssertEqual(engine.evaluate(mediaId: "m1", error: err403), .retry(evictCache: true))
        XCTAssertEqual(engine.evaluate(mediaId: "m1", error: err403), .skipToNext)

        engine.markRecovered(mediaId: "m1")
        XCTAssertEqual(engine.evaluate(mediaId: "m1", error: err403), .retry(evictCache: true))

        // Exhaust consecutive error cap (max 5).
        for idx in 2...5 {
            _ = engine.evaluate(mediaId: "m\(idx)", error: err403)
        }
        XCTAssertEqual(engine.evaluate(mediaId: "m99", error: err403), .stop)
    }
}

private final class CacheStubHTTP: HTTPPerforming, @unchecked Sendable {
    let responses: [String: Data]
    init(responses: [String: Data]) { self.responses = responses }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let key = request.url?.absoluteString ?? ""
        let payload = responses[key] ?? Data()
        let status = responses[key] != nil ? 200 : 404
        return (payload, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}
