# YumaPlayer Android → iOS Architecture Map

> **Reference Commit:** `420ff4b` (`https://github.com/MuwMx/YumaPlayer`)  
> **Reference Path:** `reference-android/` (excluded from git)  
> **Target:** iOS 17.0+, **Swift 5 language mode** (`SWIFT_VERSION = 5.0`), SwiftUI, Xcode 16+  
> **Build Strategy:** **XcodeGen** (`project.yml`) + GitHub Actions `macos-15` unsigned `.ipa` workflow (`.github/workflows/ios-build.yml`)  
> **Design System:** YDS 2.3 (revised 2026-12-17) — **3 background presets:** `OFF`, `TONAL`, `LAVA`  
> **Android DB Schema:** Room v39 (`song.db`, 21 tables, 3 views, no FTS) → SwiftData (iOS 17 compatible `@Model` schema)

---

## 1. Scope & Build Strategy (Approved Phase 1 Baseline)

### Windows Build Strategy
- Local host is **Windows** (no `xcodebuild`/`swift`/`xcodegen` installed).
- **`project.yml`** (XcodeGen) is the single source of truth for generating `YumaPlayeriOS.xcodeproj` — never hand-edit `.pbxproj`.
- **`.github/workflows/ios-build.yml`** runs on `macos-15`, executes `xcodegen generate`, builds `YumaPlayeriOS.app` (`Release`, `generic/platform=iOS`, unsigned), zips `Payload/YumaPlayeriOS.app` into `YumaPlayeriOS-unsigned.ipa`, and uploads it as an artifact.
- **Swift 5 language mode** (`swift-tools-version: 5.10`, `SWIFT_VERSION = "5.0"`) avoids blind Swift 6 strict-concurrency compiler errors while retaining modern async/await and `@MainActor`.
- **Framework-safe package names:** Directories and SwiftPM `Package(name:)` use the `Yuma*` prefix (`YumaCoreNetwork`, `YumaCoreData`, `YumaCoreAudio`, `YumaDesignSystem`, `YumaFeatures`) so they never shadow Apple's `CoreData.framework` or `CoreAudio.framework`.

### Kept Core Features
1. **YouTube Music + Spotify Discovery** (`InnerTube`, `SpotifyCore` Login5 + anonymous TOTP + Discovery suggestions, `YumaCipher` via `JavaScriptCore`).
2. **Apple Music–Style Word-Synced Lyrics** (`YumaKaraokeView`, 6 lyrics providers + aggregator + romanization + standard/AI translation + quote card exporter).
3. **Hi-Res FLAC + AAC Fallback** (Monochrome & Qobuz/QBDLX lossless streaming/caching with automatic fallback to YouTube Music AAC/M4A).
4. **Dual-Deck Playback + 10-Band EQ & `PeakLimiter`** (`AVAudioEngine` dual-deck crossfade/Smart Automix, 10-band EQ `31–16000 Hz`, 8 presets, `PeakLimiter`, loudness normalization from `perceptualLoudnessDb`, pitch/tempo, sleep timer).
5. **Dolby Atmos Passthrough** (automatic detector for multichannel / Dolby Atmos `E-AC-3` / JOC local files routing through **`AVPlayer`** with Spatial Audio enabled, bypassing the stereo `AVAudioEngine` EQ and showing a **Dolby Atmos** badge in the player).
6. **Local File Importer** (`UIDocumentPickerViewController` for FLAC, ALAC, MP3, AAC, M4A, WAV, and Dolby Atmos `.m4a`/`.mp4`/`.ec3`/`.ac4`).
7. **YDS 2.3 Glassmorphism UI** (floating navigation dock, gesture player sheet, `SpoilerVeil`, `YumaGooSwitch`, `YumaElasticSlider`, `YumaPopupSheet`, `YumaMorphingHeader`, Canvas/Video modes, and **3 background presets only: `OFF`, `TONAL`, `LAVA`**).

### Explicitly Dropped Features (Zero Targets / Zero Dead Code)
- `CarPlay`
- `WidgetKit` (Glance widgets)
- `Discord RPC` / OAuth
- `Together` mode (LAN & Online)
- `ShazamKit` / acoustic recognition
- `BitChord Addons` (`:addons`)
- `SponsorBlock`
- `Last.fm` / `ListenBrainz` scrobbling
- `libopus` / `kopus` (`YumaOpusBridge`) — native AAC/M4A/FLAC/ALAC/MP3/WAV only
- 11 extra background presets (`CIRCLES`, `RINGS`, `MESH`, `GRID`, `PARTICLES`, `SNOW`, `SPACE`, `AURORA_FIELD`, `PIXEL_SNOW`, `AURORA_SNOW`, `DOT_GRID`)

### Key Codebase Realities Verified from `reference-android/` (`420ff4b`)
| Topic | Initial Assumption | Verified Android Source | iOS Port Decision |
| :--- | :--- | :--- | :--- |
| **Design system** | YDS 2.1 | **YDS 2.3** (`docs/design/YDS.md`) | Port YDS 2.3 tokens & segmented glass lighting |
| **Spotify Auth** | `sp_dc` cookie capture | Deprecated & cleared (`LegacySessionCleared`). Uses **Login5 protobuf** (`Email OTP` + `Google OAuth WebView` + Hashcash + `clienttoken`) + TOTP | Port Login5 + Google OAuth `WKWebView` + anonymous TOTP |
| **Encryption** | Google Tink | Not used anywhere. Only `SpotifySessionVault.kt` uses Android KeyStore AES-256-GCM | Store **all** credentials in **iOS Keychain Services** |
| **EQ & Loudness** | 5-band EQ + EBU R128 | 20-band-capable RBJ DSP, **10-band AudioLab UI** (`±12 dB`, 8 presets) + `PeakLimiter`; loudness from YT `perceptualLoudnessDb` (`[0.25, 1.414]`) | Ship **10-band EQ + `PeakLimiter`** (RBJ biquad) + YT `perceptualLoudnessDb` normalization |
| **Nav dock** | `FluidTabsContainer` | Does not exist — real component is `FloatingNavigationToolbar` | Port `FloatingNavigationToolbar` |
| **Android bugs** | — | `MixSortDescendingKey` collided with `"albumSortDescending"`; `ACCOUNT_PREF_KEYS` omitted AI/Qobuz/Monochrome secrets | Fixed in `YumaPreferences` & `YumaBackup` |
| **Licensing** | GPLv3 | Root is **GPLv3**; `app/src/main/cpp/analyzer/*` is **AGPLv3+**; `:moriextractor` carries a proprietary notice | Reimplement clean Swift/`Accelerate` analysis if avoiding AGPLv3; review `:moriextractor` notice before shipping |

---

## 2. Swift Package & Target Topology

```
┌────────────────────────────────────────────────────────────────────┐
│                    YumaPlayeriOS (App Target)                      │
│   @main lifecycle, SwiftData container, DI wiring, Info.plist      │
└───────────────────────────────┬────────────────────────────────────┘
                                │
                        ┌───────▼───────┐
                        │  YumaFeatures │ (SPM)
                        │  RootShell &  │
                        │  Feature UIs  │
                        └──┬───┬───┬──┬─┘
           ┌───────────────┘   │   │  └──────────────────┐
           ▼                   ▼   ▼                     ▼
┌──────────────────┐ ┌──────────────┐ ┌──────────────┐ ┌─────────────────┐
│ YumaDesignSystem │ │ YumaCoreAudio│ │ YumaCoreData │ │ YumaCoreNetwork │
│  - YDS           │ │ - YumaAudio- │ │ - YumaPer-   │ │ - YumaCore      │
│  - YumaShaders   │ │   DSP        │ │   sistence   │ │ - YumaTransport │
│    (.metal)      │ │ - YumaAudio- │ │ - YumaPref-  │ │ - YumaCipher    │
│  - YumaComponents│ │   Engine     │ │   erences    │ │ - InnerTube     │
│    (OFF/TONAL/   │ │   (Dual-Deck │ │ - YumaKey-   │ │ - SpotifyCore   │
│     LAVA only)   │ │   + Atmos    │ │   chain      │ │ - FlacCore      │
│                  │ │   AVPlayer   │ │ - YumaBackup │ │ - YumaLyrics    │
│                  │ │   Router)    │ │              │ │ - YumaCanvas    │
│                  │ │ - YumaSession│ │              │ │                 │
│                  │ │ - YumaVideo  │ │              │ │                 │
└──────────────────┘ └──────┬───────┘ └──────┬───────┘ └─────────────────┘
                            └────────┬───────┘
                                     ▼ (both depend on YumaCoreNetwork/YumaCore)
```

---

## 3. Complete 22-Module Mapping Table

| # | Android Module | iOS Package / Target | Status / Porting Note |
| :-: | :--- | :--- | :--- |
| 1 | `:app` | `YumaPlayeriOS` + `YumaFeatures` + `YumaCoreAudio` + `YumaCoreData` | **Trimmed:** Drop Glance widgets, Android Auto, Discord, Together, SponsorBlock, ListenBrainz, Updater APK install, TV Leanback, `yumapass` USB bypass |
| 2 | `:designsystem` | `YumaDesignSystem` (`YDS`, `YumaShaders`, `YumaComponents`) | **Kept (YDS 2.3)** — background presets reduced to **`OFF`, `TONAL`, `LAVA`** |
| 3 | `:database` | `YumaCoreData/YumaPersistence` | **Kept** — SwiftData `@Model` schema (21 entities; composite `compositeKey` for iOS 17 uniqueness instead of iOS 18 `#Unique`) |
| 4 | `:core` | `YumaCoreNetwork/YumaCore` | **Kept** — `ColorMath`, `PaletteMath`, `ImageMath`, `Interpolation`, `StringDistance`, packed models, `AudioSignalBadge` |
| 5 | `:core:innertube` | `YumaCoreNetwork/InnerTube` | **Kept** — YouTube Music API (`WEB_REMIX`, `VISIONOS`, fallback ladder, `SAPISIDHASH`, PO token, `visitorData`, `MusicVideoCounterpart`) |
| 6 | `:core:audio-dsp` | `YumaCoreAudio/YumaAudioDSP` | **Kept (core)** — **10-band EQ (`31–16000 Hz`, 8 presets) + `PeakLimiter`**, Crossfade/Automix math, `DjFilter` |
| 7 | `:lyrics:lrclib` | `YumaCoreNetwork/YumaLyrics` | **Kept** — `lrclib.net/api/search` |
| 8 | `:lyrics:kugou` | `YumaCoreNetwork/YumaLyrics` | **Kept** — `mobileservice.kugou.com` + `lyrics.kugou.com` |
| 9 | `:lyrics:simpmusic` | `YumaCoreNetwork/YumaLyrics` | **Kept** — `api-lyrics.simpmusic.org/v1/{videoId}` |
| 10 | `:lyrics:betterlyrics` | `YumaCoreNetwork/YumaLyrics` | **Kept** — `lyrics-api.boidu.dev/` (TTML + QRC word/syllable sync) |
| 11 | `:lyrics:unison` | `YumaCoreNetwork/YumaLyrics` | **Kept** — `unison.boidu.dev/` |
| 12 | `:lyrics:youlyplus` | `YumaCoreNetwork/YumaLyrics` | **Kept** — `lyricsplus.binimum.org` / `lyricsplus.prjktla.workers.dev` |
| 13 | `:lastfm` | — | **Dropped** |
| 14 | `:canvas` | `YumaCoreNetwork/YumaCanvas` | **Kept** — BetterLyrics, Apple Music (dynamic JWT), TIDAL, Spotify Canvas |
| 15 | `:shazamkit` | — | **Dropped** |
| 16 | `:spotifycore` | `YumaCoreNetwork/SpotifyCore` | **Kept** — Login5 protobuf (Email OTP + Google OAuth `WKWebView`), anonymous TOTP, Pathfinder GraphQL, `spclient`, Discovery suggestions |
| 17 | `:flaccore` | `YumaCoreNetwork/FlacCore` | **Kept** — Monochrome (Streamer/Relay + Turnstile `WKWebView`) + Qobuz/QBDLX (MD5 signer, pool rotation) + parallel race |
| 18 | `:addons` | — | **Dropped** |
| 19 | `:moriextractor` | `YumaCoreNetwork/YumaCipher` | Optional client behind `CipherEngine` protocol (check proprietary notice first) |
| 20 | `:morideobfuscator` | `YumaCoreNetwork/YumaCipher` | **Kept** — `JavaScriptCore` (`JSContext`) local player JS deciphering |
| 21 | `:morideobfuscator-quickjs` | `YumaCoreNetwork/YumaCipher` | **Kept** — `JavaScriptCore` runtime for `youtubei.bundle.js` (or optional QuickJS only if required) |
| 22 | `:cipher-api` | `YumaCoreNetwork/YumaCipher` | **Kept** — `CipherEngine` protocol & fallback bridge |

### Native C++ Libraries (`app/src/main/cpp/`)
| Library | iOS Disposition |
| :--- | :--- |
| `yuma_analysis` (AGPLv3+) | Optional Swift + `Accelerate`/`vDSP` tempo/beat/cue analyzer for Smart Automix (Phase 3) |
| `yumapass` | **Dropped** (Android USB DAC bypass; CoreAudio handles sample rate & spatial routes natively) |
| `mochystage` | **Dropped** (external binary not in repo) |

---

## 4. Audio Engine & Dolby Atmos Passthrough Architecture

```
                         ┌──────────────────────────────────┐
                         │    SpatialPassthroughRouter      │
                         │  (DolbyAtmosDetector via         │
                         │   AVURLAsset + CMFormatDesc)     │
                         └───────────┬──────────┬───────────┘
                                     │          │
        E-AC-3 ('ec-3'), JOC ('ec+3'),          │  FLAC, ALAC, MP3, AAC, M4A, WAV
        AC-3 ('ac-3'), AC-4 ('ac-4'),           │  (mono / stereo ≤ 2 ch)
        or multichannel (> 2 channels)          │
                     │                          ▼
                     ▼                ┌──────────────────────────────┐
      ┌──────────────────────────┐    │ Dual-Deck AVAudioEngine      │
      │  AVPlayer (Passthrough)  │    │  Deck A / Deck B             │
      │  allowedAudioSpatial-    │    │  (AVAudioPlayerNode)         │
      │   izationFormats =       │    │  + Crossfade / Smart Automix │
      │   .multichannel          │    │  + 10-Band EQ (31–16k Hz)    │
      │  BYPASSES stereo EQ &    │    │  + PeakLimiter (5ms lookahead│
      │   PeakLimiter completely │    │    25ms hold, 150ms release) │
      │  Badge: "Dolby Atmos"    │    │  + perceptualLoudnessDb gain │
      └──────────────────────────┘    │  Badge: Hi-Res/Lossless/AAC  │
                     │                └──────────────┬───────────────┘
                     └───────────────┬───────────────┘
                                     ▼
                    AVAudioSession (.playback, .longFormAudio)
               MPNowPlayingInfoCenter + MPRemoteCommandCenter
```

### Atmos Detection Rules (`DolbyAtmosDetector`)
1. Inspect audio tracks asynchronously via `asset.loadTracks(withMediaType: .audio)` and `track.load(.formatDescriptions)`.
2. Extract `subType = CMFormatDescriptionGetMediaSubType(desc)` and `asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee`.
3. Detect:
   - **`'ec+3'` (`0x65632B33`)** or **`'ac-4'` (`0x61632D34`)** → **Dolby Atmos** (`.avPlayerSpatialPassthrough`, badge `.dolbyAtmos`).
   - **`kAudioFormatEnhancedAC3` (`'ec-3'`)** → inspect format description extensions for JOC/spatial metadata (`joc`, `complexity`, `spatial`) or `mChannelsPerFrame > 2` → **Dolby Atmos** if JOC/spatial metadata present, else **Multichannel Spatial** (`.avPlayerSpatialPassthrough`).
   - **`kAudioFormatAC3` (`'ac-3'`)** or any format with **`mChannelsPerFrame > 2`** → **Multichannel Spatial** (`.avPlayerSpatialPassthrough`, badge `.multichannelSpatial`).
   - All mono/stereo PCM/FLAC/ALAC/MP3/AAC/WAV → **`.avAudioEngineStereo`** (10-band EQ + `PeakLimiter` active; badge `.hiResLossless` if `sampleRate > 48_000` or bit depth `> 16`, `.lossless` for FLAC/ALAC/WAV, else `.aac`).
4. **Mutual Exclusion Guarantee:** Entering `.avPlayerSpatialPassthrough` immediately stops/pauses the `AVAudioEngine` decks before starting `AVPlayer`; returning to `.avAudioEngineStereo` pauses and clears `AVPlayer.replaceCurrentItem(with: nil)`.

### Source-Scoped Disk Caches (`Library/Caches/Yuma/`)
- `Streams/` — default `1024 MB` LRU, strict keys `stream_v2_YT_MUSIC_<id>` and `stream_v2_FLAC_<id>`.
- `Downloads/` — unbounded, `isExcludedFromBackup = true` (N+1 prefetch writes here).
- `Canvas/` — default `256 MB` LRU, max `4096×4096`.
- `Artwork/` — `256 MB` `URLCache`.

---

## 5. Persistence & Security Mapping

- **SwiftData (`YumaCoreData/YumaPersistence`)**: All 21 tables mapped to iOS 17–safe `@Model` classes (`SongModel`, `ArtistModel`, `AlbumModel`, `PlaylistModel`, `SongArtistLink`, `SongAlbumLink`, `AlbumArtistLink`, `PlaylistSongEntry`, `SearchHistoryEntry`, `AudioFormatRecord`, `LyricsRecord`, `PlaybackEvent`, `RelatedSongLink`, `SetVideoIdRecord`, `MonthlyPlayCount`, `TagModel`, `PlaylistTagLink`, `LibraryTopMix`, `LibraryTopMixEntry`, `SpotifyMatchRecord`, `TrackAnalysisRecord`).
- **Keychain (`YumaCoreData/YumaKeychain`)**: `kSecAttrAccessibleAfterFirstUnlock` storing `spotify.login5.*`, `spotify.tokens.*`, `youtube.cookie`, `youtube.visitorData`, `youtube.dataSyncId`, `youtube.poToken*`, `qobuz.userAuthToken`, `qobuz.appSecret`, `monochrome.session`, `ai.apiKey`, `proxy.username`, `proxy.password`.
- **`UserDefaults` (`YumaCoreData/YumaPreferences`)**: Non-sensitive settings only, including `HomeBackgroundStyle` (`OFF`, `TONAL`, `LAVA`), EQ/AudioLab state, lyrics prefs, cache limits, and fixed `mixSortDescending` key.
- **`YumaBackup`**: Unencrypted JSON/ZIP export of library + preferences, with **strict** exclusion of every secret key unless user explicitly opts in.

---

## 6. YDS 2.3 & Reduced Metal Shader Mapping

- **Background Presets (`HomeBackgroundStyle` — 3 only):**
  1. `OFF` — solid YDS surface (`#000000` pure black or `#121212`/tonal light surface).
  2. `TONAL` — dual radial container-tinted gradients (top-aligned, zero continuous GPU tick).
  3. `LAVA` — Metal `.colorEffect` 8-blob metaball shader (`YumaShaders.metal`), smoothstep body + halo, optional `CoreMotion` tilt parallax.
- **Other Kept Metal Shaders (`YumaShaders.metal`):**
  - **Player Live Ambient Backdrop** (4-tone mesh + undulating sine ribbon + grain, 30 fps).
  - **Progressive Variable Blur** (separable Gaussian ramp for floating player/lyrics overlays).
- **Build Secrets (`Config/Defaults.xcconfig`, overridden by gitignored `Config/Secrets.xcconfig`):**
  - `CANVAS_BEARER_TOKEN`, `CANVAS_TIDAL_TOKEN`, `EXTRACTOR_BEARER`.

---

## 7. Phased Implementation Roadmap

1. **Phase 1 (Current):** Updated `ARCHITECTURE_MAP.md`, XcodeGen `project.yml`, `.github/workflows/ios-build.yml` (`macos-15` unsigned `.ipa`), 5 Swift Packages (Swift 5 mode), `DolbyAtmosDetector` + `SpatialPassthroughRouter`, YDS 2.3 tokens + `OFF`/`TONAL`/`LAVA` shaders, `RootShellView`.
2. **Phase 2 (`YumaCoreNetwork` + `YumaCoreData`):** Port `InnerTube`, `SpotifyCore` (Login5 + Discovery), `FlacCore` (Monochrome + Qobuz), `YumaCipher` (`JavaScriptCore`), proxy/DoH transport, SwiftData repositories, unit tests.
3. **Phase 3 (`YumaCoreAudio`):** Full dual-deck `AVAudioEngine` crossfade/Smart Automix, 10-band RBJ EQ + `PeakLimiter` render tap, `perceptualLoudnessDb` normalization, 3 source-scoped disk caches, N+1 prefetch, stall recovery, full Atmos `AVPlayer` transport controls, `UIDocumentPickerViewController` local importer, `MPNowPlayingInfoCenter` / `MPRemoteCommandCenter`.
4. **Phase 4 (`YumaDesignSystem` + Core UI):** Full YDS 2.3 components (`FloatingNavigationToolbar`, `YumaPopupSheet`, `YumaGooSwitch`, `YumaElasticSlider`, `YumaMorphingHeader`, `SpoilerVeil`), gesture `UnifiedPlayerSheet`, `FullPlayer` (with Dolby Atmos / Hi-Res badge), `QueueSheet`, Video & Canvas modes, Home / Spotify Home / Search / Library / Details screens.
5. **Phase 5 (Lyrics & Polish):** All 6 lyrics providers + aggregator, 3-tier `YumaKaraokeView` (original, romanization, standard/AI translation), `ImageRenderer` quote cards, onboarding, backup/restore, Settings (List/Bento), accessibility & Reduce Motion pass, CI `.ipa` verification.
