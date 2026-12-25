import InnerTube
import SpotifyCore
import SwiftData
import SwiftUI
import YDS
import YumaComponents
import YumaCore
import YumaPersistence

private struct ScrollOffsetPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

public struct HomeView: View {
    @ObservedObject var container: AppContainer
    let colors: YumaColorScheme
    let onDockVisibilityChange: (Bool) -> Void
    let onOpenSettings: () -> Void

    @Environment(\.modelContext) private var modelContext
    @State private var ytSections: [InnerTubeHomeSection] = []
    @State private var spotifySections: [SpotifyDiscoverySection] = []
    @State private var radioTracks: [TrackSummary] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var lastScrollOffset: CGFloat = 0

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                GeometryReader { proxy in
                    Color.clear
                        .preference(
                            key: ScrollOffsetPreferenceKey.self,
                            value: proxy.frame(in: .named("homeScroll")).minY
                        )
                }
                .frame(height: 0)

                header

                if isLoading && ytSections.isEmpty && spotifySections.isEmpty {
                    ProgressView()
                        .tint(colors.primary)
                        .frame(maxWidth: .infinity, minHeight: 160)
                }

                if let errorMessage = errorMessage, ytSections.isEmpty && spotifySections.isEmpty {
                    errorCard(message: errorMessage)
                }

                if !radioTracks.isEmpty {
                    shelf(title: "Up Next Radio", subtitle: "YouTube Music", tracks: radioTracks)
                }

                ForEach(ytSections) { section in
                    shelf(title: section.title, subtitle: "YouTube Music", tracks: section.items)
                }

                ForEach(spotifySections) { section in
                    shelf(title: section.title, subtitle: "Spotify Discovery", tracks: section.items)
                }
            }
            .padding(.horizontal, YDSTokens.screenHorizontalPadding)
            .padding(.top, 12)
            .padding(.bottom, 160)
        }
        .coordinateSpace(name: "homeScroll")
        .onPreferenceChange(ScrollOffsetPreferenceKey.self) { newY in
            let delta = newY - lastScrollOffset
            if delta < -8 && newY < -20 {
                onDockVisibilityChange(false)
            } else if delta > 8 || newY >= -10 {
                onDockVisibilityChange(true)
            }
            lastScrollOffset = newY
        }
        .refreshable {
            await loadFeeds(force: true)
        }
        .task {
            if ytSections.isEmpty && spotifySections.isEmpty {
                await loadFeeds(force: false)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("YumaPlayer")
                    .font(.largeTitle.bold())
                    .foregroundStyle(colors.textPrimary)
                Text("Quick Picks & Discovery")
                    .font(.subheadline)
                    .foregroundStyle(colors.textSecondary)
            }
            Spacer()
            Button(action: onOpenSettings) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(colors.textPrimary)
                    .frame(width: 40, height: 40)
                    .background(colors.glassBackground, in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.7))
            }
            .buttonStyle(YumaPressButtonStyle())
            .accessibilityLabel("Settings")
        }
    }

    private func errorCard(message: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Couldn't load live feeds")
                .font(.headline)
                .foregroundStyle(colors.textPrimary)
            Text(message)
                .font(.caption)
                .foregroundStyle(colors.textSecondary)
            Button {
                Task { await loadFeeds(force: true) }
            } label: {
                Text("Retry")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(colors.primary, in: Capsule())
            }
            .buttonStyle(YumaPressButtonStyle())
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .yumaGlassCard(position: .single, colors: colors)
    }

    private func shelf(title: String, subtitle: String, tracks: [TrackSummary]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.title3.bold())
                    .foregroundStyle(colors.textPrimary)
                    .lineLimit(1)
                Spacer()
                Text(subtitle)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(colors.textSecondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(tracks) { track in
                        Button {
                            container.playTrack(track, fromQueue: tracks, context: modelContext)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                YumaArtworkView(
                                    url: track.artworkURL,
                                    size: 136,
                                    cornerRadius: 16,
                                    tint: colors.primary
                                )
                                Text(track.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(colors.textPrimary)
                                    .lineLimit(1)
                                    .frame(width: 136, alignment: .leading)
                                Text(track.artist)
                                    .font(.caption)
                                    .foregroundStyle(colors.textSecondary)
                                    .lineLimit(1)
                                    .frame(width: 136, alignment: .leading)
                            }
                        }
                        .buttonStyle(YumaPressButtonStyle())
                    }
                }
            }
        }
    }

    private func loadFeeds(force: Bool) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            async let homeTask = container.innerTube.homeQuickPicks()
            let homeResult = try await homeTask
            ytSections = homeResult.sections

            if let seedTrack = homeResult.sections.first?.items.first {
                if let next = try? await container.innerTube.upNextRadio(videoId: seedTrack.id) {
                    radioTracks = next.items
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        if let spotify = try? await container.spotifyDiscovery.fetchHomeSuggestions() {
            spotifySections = spotify
        }
    }
}
