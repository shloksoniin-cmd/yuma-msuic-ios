import SwiftUI
import YDS
import YumaAudioDSP
import YumaAudioEngine
import YumaComponents
import YumaCore
import YumaLyrics
import YumaPreferences

private enum RootTab: String, CaseIterable, Identifiable {
    case home = "Home"
    case search = "Search"
    case library = "Library"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .home: return "house.fill"
        case .search: return "magnifyingglass"
        case .library: return "music.note.list"
        }
    }
}

/// Phase 1 compiling shell showcasing YDS 2.3 glass cards, the 3 background presets
/// (`OFF`, `TONAL`, `LAVA`), Dolby Atmos passthrough routing via `.fileImporter`,
/// floating navigation dock, and `YumaKaraokeView`.
public struct RootShellView: View {
    @ObservedObject private var preferences: AppPreferences
    @ObservedObject private var spatialRouter: SpatialPassthroughRouter

    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedTab: RootTab = .home
    @State private var isPlayerSheetPresented = false
    @State private var isFileImporterPresented = false
    @State private var importedFileName: String?

    public init(preferences: AppPreferences, spatialRouter: SpatialPassthroughRouter) {
        self.preferences = preferences
        self.spatialRouter = spatialRouter
    }

    public var body: some View {
        let colors = YumaColorScheme.make(
            colorScheme: colorScheme,
            pureBlack: preferences.pureBlack
        )

        ZStack(alignment: .bottom) {
            YumaBackgroundView(
                style: preferences.homeBackgroundStyle,
                colors: colors
            )

            ScrollView {
                VStack(alignment: .leading, spacing: YDSTokens.sectionSpacing) {
                    header(colors: colors)
                    backgroundPresetGroup(colors: colors)
                    audioRoutingGroup(colors: colors)
                    eqPreviewGroup(colors: colors)
                }
                .padding(.horizontal, YDSTokens.screenHorizontalPadding)
                .padding(.top, 16)
                .padding(.bottom, 150)
            }

            VStack(spacing: 6) {
                miniPlayerBar(colors: colors)
                floatingDock(colors: colors)
            }
            .padding(.horizontal, YDSTokens.screenHorizontalPadding)
            .padding(.bottom, 10)
        }
        .sheet(isPresented: $isPlayerSheetPresented) {
            playerSheet(colors: colors)
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(YDSTokens.bottomSheetCornerRadius)
        }
        .fileImporter(
            isPresented: $isFileImporterPresented,
            allowedContentTypes: LocalMediaImporter.supportedContentTypes,
            allowsMultipleSelection: false
        ) { result in
            if case let .success(urls) = result, let url = urls.first {
                importedFileName = url.lastPathComponent
                Task {
                    _ = await spatialRouter.routeAndPrepare(
                        url: url,
                        allowSpatialPassthrough: preferences.spatialAtmosPassthrough,
                        isSecurityScoped: true
                    )
                    isPlayerSheetPresented = true
                }
            }
        }
    }

    private func header(colors: YumaColorScheme) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("YumaPlayer")
                    .font(.largeTitle.bold())
                    .foregroundStyle(colors.textPrimary)
                Text("Phase 1 · YDS 2.3 · \(selectedTab.rawValue)")
                    .font(.subheadline)
                    .foregroundStyle(colors.textSecondary)
            }
            Spacer()
            AudioSignalBadgeView(badge: spatialRouter.activeSignalBadge)
        }
    }

    private func backgroundPresetGroup(colors: YumaColorScheme) -> some View {
        VStack(alignment: .leading, spacing: YDSTokens.segmentGap) {
            Text("Background")
                .font(.caption.weight(.semibold))
                .foregroundStyle(colors.textSecondary)
                .padding(.horizontal, 6)
                .padding(.bottom, 2)

            ForEach(Array(HomeBackgroundStyle.allCases.enumerated()), id: \.element.id) { index, style in
                let position = YumaSegmentPosition.from(index: index, count: HomeBackgroundStyle.allCases.count)
                Button {
                    withAnimation(YumaMotion.spatialStandard) {
                        preferences.homeBackgroundStyle = style
                    }
                } label: {
                    HStack {
                        Text(style.displayName)
                            .font(.headline)
                            .foregroundStyle(colors.textPrimary)
                        Spacer()
                        if preferences.homeBackgroundStyle == style {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(colors.primary)
                        }
                    }
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                    .yumaGlassCard(position: position, colors: colors)
                }
                .buttonStyle(YumaPressButtonStyle())
            }
        }
    }

    private func audioRoutingGroup(colors: YumaColorScheme) -> some View {
        VStack(alignment: .leading, spacing: YDSTokens.segmentGap) {
            Text("Audio Engine & Dolby Atmos")
                .font(.caption.weight(.semibold))
                .foregroundStyle(colors.textSecondary)
                .padding(.horizontal, 6)
                .padding(.bottom, 2)

            Button {
                isFileImporterPresented = true
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Import Local / Atmos Track")
                            .font(.headline)
                            .foregroundStyle(colors.textPrimary)
                        Text(importedFileName ?? "FLAC, ALAC, AAC, WAV, or E-AC-3/JOC")
                            .font(.caption)
                            .foregroundStyle(colors.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "doc.badge.plus")
                        .foregroundStyle(colors.primary)
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: YDSTokens.preferenceRowMinHeight)
                .yumaGlassCard(position: .first, colors: colors)
            }
            .buttonStyle(YumaPressButtonStyle())

            Button {
                let next: AudioSignalBadge = spatialRouter.isSpatialAtmosActive ? .hiResLossless : .dolbyAtmos
                spatialRouter.setPreviewBadge(next)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Active Route")
                            .font(.headline)
                            .foregroundStyle(colors.textPrimary)
                        Text(spatialRouter.activeRoute == .avPlayerSpatialPassthrough
                             ? "AVPlayer Spatial Passthrough (EQ bypassed)"
                             : "Dual-Deck AVAudioEngine (10-Band EQ + Limiter)")
                            .font(.caption)
                            .foregroundStyle(colors.textSecondary)
                    }
                    Spacer()
                    Text("Toggle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(colors.primary)
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: YDSTokens.preferenceRowMinHeight)
                .yumaGlassCard(position: .last, colors: colors)
            }
            .buttonStyle(YumaPressButtonStyle())
        }
    }

    private func eqPreviewGroup(colors: YumaColorScheme) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("10-Band EQ + PeakLimiter")
                .font(.caption.weight(.semibold))
                .foregroundStyle(colors.textSecondary)
                .padding(.horizontal, 6)

            HStack {
                Text("\(EQConstants.standardFrequenciesHz.count) bands · 31–16k Hz")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(colors.textPrimary)
                Spacer()
                Text("\(EQPreset.builtInPresets.count) presets")
                    .font(.caption)
                    .foregroundStyle(colors.textSecondary)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 54)
            .yumaGlassCard(position: .single, colors: colors)
        }
    }

    private func miniPlayerBar(colors: YumaColorScheme) -> some View {
        Button {
            isPlayerSheetPresented = true
        } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(colors.primary.opacity(0.32))
                    .frame(width: 42, height: 42)
                    .overlay(Image(systemName: "music.note").foregroundStyle(.white))

                VStack(alignment: .leading, spacing: 2) {
                    Text(importedFileName ?? "Ready for Playback")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(colors.textPrimary)
                        .lineLimit(1)
                    Text(spatialRouter.activeSignalBadge.rawValue)
                        .font(.caption)
                        .foregroundStyle(colors.textSecondary)
                }
                Spacer()
                Image(systemName: "play.fill")
                    .foregroundStyle(colors.textPrimary)
                    .padding(.trailing, 4)
            }
            .padding(.horizontal, 12)
            .frame(height: YDSTokens.miniPlayerHeight)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: YDSTokens.glassBorderThickness)
            )
        }
        .buttonStyle(YumaPressButtonStyle())
    }

    private func floatingDock(colors: YumaColorScheme) -> some View {
        HStack(spacing: 4) {
            ForEach(RootTab.allCases) { tab in
                let active = selectedTab == tab
                Button {
                    withAnimation(YumaMotion.liquidTabSpring) {
                        selectedTab = tab
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab.iconName)
                            .font(.system(size: 16, weight: .semibold))
                        if active {
                            Text(tab.rawValue)
                                .font(.system(size: 13, weight: .semibold))
                        }
                    }
                    .foregroundStyle(active ? colors.primary : colors.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        active ? colors.primary.opacity(0.14) : Color.clear,
                        in: Capsule()
                    )
                }
            }
        }
        .padding(4)
        .frame(height: YDSTokens.floatingToolbarHeight)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.16), lineWidth: YDSTokens.glassBorderThickness)
        )
    }

    private func playerSheet(colors: YumaColorScheme) -> some View {
        ZStack {
            YumaBackgroundView(style: .tonal, colors: colors)
            VStack(spacing: 16) {
                HStack {
                    Spacer()
                    AudioSignalBadgeView(badge: spatialRouter.activeSignalBadge)
                    Spacer()
                }
                .padding(.top, 20)

                YumaKaraokeView(
                    lines: Self.demoLyrics,
                    currentTimeMs: 3200
                )
            }
        }
    }

    private static let demoLyrics: [LyricLine] = [
        LyricLine(
            id: 0,
            startTimeMs: 0,
            endTimeMs: 2500,
            text: "Waiting for your first track"
        ),
        LyricLine(
            id: 1,
            startTimeMs: 2600,
            endTimeMs: 5500,
            text: "Word synced karaoke ready",
            romanizedText: "YDS 2.3 · 3-tier lyrics",
            translatedText: "Live providers arrive in Phase 5",
            words: [
                LyricWordTiming(id: 0, text: "Word", startTimeMs: 2600, endTimeMs: 3100),
                LyricWordTiming(id: 1, text: "synced", startTimeMs: 3100, endTimeMs: 3700),
                LyricWordTiming(id: 2, text: "karaoke", startTimeMs: 3700, endTimeMs: 4600),
                LyricWordTiming(id: 3, text: "ready", startTimeMs: 4600, endTimeMs: 5500)
            ]
        ),
        LyricLine(
            id: 2,
            startTimeMs: 5600,
            endTimeMs: 9000,
            text: "Dolby Atmos bypasses stereo EQ"
        )
    ]
}
