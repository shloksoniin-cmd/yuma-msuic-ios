import SwiftUI
import YDS
import YumaAudioEngine
import YumaComponents
import YumaCore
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

/// Phase 4 root shell composing `HomeView`, `SearchView`, `LibraryView`, the floating
/// `.ultraThinMaterial` Mini-Player (expandable via `DragGesture` + spring physics),
/// and the hide-on-scroll `FloatingNavigationToolbar`.
public struct RootShellView: View {
    @ObservedObject private var container: AppContainer
    @ObservedObject private var preferences: AppPreferences
    @ObservedObject private var playback: PlaybackController

    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedTab: RootTab = .home
    @State private var isDockVisible = true
    @State private var isNowPlayingExpanded = false
    @State private var isSettingsPresented = false
    @State private var miniPlayerDragY: CGFloat = 0

    public init(container: AppContainer) {
        self.container = container
        self.preferences = container.preferences
        self.playback = container.playback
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

            Group {
                switch selectedTab {
                case .home:
                    HomeView(
                        container: container,
                        colors: colors,
                        onDockVisibilityChange: { visible in isDockVisible = visible },
                        onOpenSettings: { isSettingsPresented = true }
                    )
                case .search:
                    SearchView(container: container, colors: colors)
                case .library:
                    LibraryView(container: container, colors: colors)
                }
            }
            .scaleEffect(isNowPlayingExpanded ? YDSTokens.backdropRecessionScale : 1.0)
            .animation(YumaMotion.sheetSpring, value: isNowPlayingExpanded)

            VStack(spacing: 6) {
                miniPlayerBar(colors: colors)
                FloatingNavigationToolbar(
                    tabs: RootTab.allCases,
                    selectedTab: $selectedTab,
                    isVisible: isDockVisible,
                    colors: colors,
                    titleForTab: { $0.rawValue },
                    iconForTab: { $0.iconName }
                )
            }
            .padding(.horizontal, YDSTokens.screenHorizontalPadding)
            .padding(.bottom, 10)

            if isNowPlayingExpanded {
                NowPlayingSheetView(
                    container: container,
                    playback: playback,
                    colors: colors,
                    onDismiss: {
                        withAnimation(YumaMotion.sheetSpring) {
                            isNowPlayingExpanded = false
                        }
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(20)
            }
        }
        .sheet(isPresented: $isSettingsPresented) {
            SettingsMiniSheet(preferences: preferences, colors: colors)
                .presentationDetents([.medium, .large])
                .presentationCornerRadius(YDSTokens.bottomSheetCornerRadius)
        }
    }

    private func miniPlayerBar(colors: YumaColorScheme) -> some View {
        HStack(spacing: 12) {
            YumaArtworkView(
                url: playback.currentTrack?.artworkURL,
                size: 42,
                cornerRadius: 10,
                tint: colors.primary
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(playback.currentTrack?.title ?? "Ready to Play")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(colors.textPrimary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(playback.currentTrack?.artist ?? "YumaPlayer")
                        .font(.caption)
                        .foregroundStyle(colors.textSecondary)
                        .lineLimit(1)
                    if playback.activeSignalBadge.isSpatial || playback.activeSignalBadge == .hiResLossless {
                        AudioSignalBadgeView(badge: playback.activeSignalBadge)
                    }
                }
            }
            Spacer()
            Button {
                playback.togglePlayPause()
            } label: {
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(colors.textPrimary)
                    .frame(width: 38, height: 38)
            }
            .buttonStyle(YumaPressButtonStyle())
        }
        .padding(.horizontal, 12)
        .frame(height: YDSTokens.miniPlayerHeight)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: YDSTokens.glassBorderThickness)
        )
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        .offset(y: min(0, miniPlayerDragY * 0.4))
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(YumaMotion.sheetSpring) {
                isNowPlayingExpanded = true
            }
        }
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    if value.translation.height < 0 {
                        miniPlayerDragY = value.translation.height
                    }
                }
                .onEnded { value in
                    let shouldExpand = value.translation.height < -60 || value.predictedEndTranslation.height < -180
                    withAnimation(YumaMotion.sheetSpring) {
                        miniPlayerDragY = 0
                        if shouldExpand {
                            isNowPlayingExpanded = true
                        }
                    }
                }
        )
    }
}
