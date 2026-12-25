import SwiftData
import SwiftUI
import YDS
import YumaAudioEngine
import YumaComponents
import YumaCore
import YumaLyrics

public struct NowPlayingSheetView: View {
    @ObservedObject var container: AppContainer
    @ObservedObject var playback: PlaybackController
    let colors: YumaColorScheme
    let onDismiss: () -> Void

    @Environment(\.modelContext) private var modelContext
    @State private var dragOffsetY: CGFloat = 0
    @State private var isScrubbing = false
    @State private var scrubPosition: TimeInterval = 0
    @State private var showLyrics = false
    @State private var showQueue = false
    @State private var showEQ = false
    @State private var liked = false

    public var body: some View {
        ZStack {
            AmbientArtworkBackdrop(
                primaryTone: colors.primary,
                secondaryTone: playback.activeSignalBadge == .dolbyAtmos
                    ? Color(red: 0.24, green: 0.42, blue: 0.90)
                    : Color(red: 0.42, green: 0.24, blue: 0.78),
                deepTone: Color(red: 0.05, green: 0.05, blue: 0.08),
                accentTone: Color(red: 0.16, green: 0.56, blue: 0.78)
            )

            VStack(spacing: 18) {
                topBar

                if showLyrics {
                    YumaKaraokeView(
                        lines: Self.placeholderLyrics,
                        currentTimeMs: Int(playback.currentTimeSeconds * 1000)
                    )
                    .frame(maxHeight: .infinity)
                } else {
                    Spacer(minLength: 8)
                    YumaArtworkView(
                        url: playback.currentTrack?.artworkURL,
                        size: 292,
                        cornerRadius: 24,
                        tint: colors.primary,
                        showGlow: true
                    )
                    Spacer(minLength: 8)
                }

                trackInfoRow
                scrubber
                transportControls
                bottomActions
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .offset(y: max(0, dragOffsetY))
        .gesture(
            DragGesture(minimumDistance: 12)
                .onChanged { value in
                    if value.translation.height > 0 {
                        dragOffsetY = value.translation.height
                    }
                }
                .onEnded { value in
                    if value.translation.height > 120 || value.predictedEndTranslation.height > 260 {
                        onDismiss()
                    } else {
                        withAnimation(YumaMotion.sheetSpring) {
                            dragOffsetY = 0
                        }
                    }
                }
        )
        .sheet(isPresented: $showQueue) {
            QueueSheetView(playback: playback, colors: colors)
                .presentationDetents([.medium, .large])
                .presentationCornerRadius(YDSTokens.bottomSheetCornerRadius)
        }
        .sheet(isPresented: $showEQ) {
            EqualizerSheetView(playback: playback, colors: colors)
                .presentationDetents([.large])
                .presentationCornerRadius(YDSTokens.bottomSheetCornerRadius)
        }
        .onAppear(perform: syncLikedState)
        .onChange(of: playback.currentTrack?.id) { _, _ in
            syncLikedState()
        }
    }

    private var topBar: some View {
        VStack(spacing: 10) {
            Capsule()
                .fill(Color.white.opacity(0.32))
                .frame(width: 40, height: 5)
            HStack {
                Button(action: onDismiss) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                        .frame(width: 36, height: 36)
                }
                Spacer()
                AudioSignalBadgeView(badge: playback.activeSignalBadge)
                Spacer()
                Button {
                    showEQ = true
                } label: {
                    Image(systemName: "slider.vertical.3")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                        .frame(width: 36, height: 36)
                }
            }
        }
    }

    private var trackInfoRow: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text(playback.currentTrack?.title ?? "Not Playing")
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(playback.currentTrack?.artist ?? "Choose a track to begin")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
            }
            Spacer()
            Button {
                if let track = playback.currentTrack {
                    liked = container.toggleLike(for: track, context: modelContext)
                }
            } label: {
                Image(systemName: liked ? "heart.fill" : "heart")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(liked ? colors.primary : .white.opacity(0.85))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(YumaPressButtonStyle())
        }
    }

    private var scrubber: some View {
        let total = max(1, playback.durationSeconds > 0 ? playback.durationSeconds : (playback.currentTrack?.durationSeconds ?? 1))
        let displayed = isScrubbing ? scrubPosition : min(playback.currentTimeSeconds, total)

        return VStack(spacing: 6) {
            Slider(
                value: Binding(
                    get: { displayed },
                    set: { newValue in
                        scrubPosition = newValue
                        isScrubbing = true
                    }
                ),
                in: 0...total,
                onEditingChanged: { editing in
                    if !editing {
                        playback.seek(to: scrubPosition)
                        isScrubbing = false
                    }
                }
            )
            .tint(.white)

            HStack {
                Text(formatTime(displayed))
                Spacer()
                Text(formatTime(total))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(0.66))
        }
    }

    private var transportControls: some View {
        HStack(spacing: 24) {
            Button {
                playback.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(playback.queue.shuffleEnabled ? colors.primary : .white.opacity(0.72))
            }

            Button {
                Task { await playback.skipPrevious() }
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
            }

            Button {
                playback.togglePlayPause()
            } label: {
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 72, height: 72)
                    .background(.white, in: Circle())
            }
            .buttonStyle(YumaPressButtonStyle())

            Button {
                Task { await playback.skipNext() }
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
            }

            Button {
                playback.cycleRepeatMode()
            } label: {
                Image(systemName: playback.queue.repeatMode == .one ? "repeat.1" : "repeat")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(playback.queue.repeatMode != .off ? colors.primary : .white.opacity(0.72))
            }
        }
    }

    private var bottomActions: some View {
        HStack {
            Button {
                withAnimation(YumaMotion.spatialStandard) {
                    showLyrics.toggle()
                }
            } label: {
                Label("Lyrics", systemImage: "quote.bubble")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(showLyrics ? colors.primary : .white.opacity(0.84))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(showLyrics ? 0.18 : 0.08), in: Capsule())
            }

            Spacer()

            Button {
                showEQ = true
            } label: {
                Label("EQ", systemImage: "slider.horizontal.3")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.84))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.08), in: Capsule())
            }

            Spacer()

            Button {
                showQueue = true
            } label: {
                Label("Queue", systemImage: "list.bullet")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.84))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.08), in: Capsule())
            }
        }
    }

    private func syncLikedState() {
        if let id = playback.currentTrack?.id {
            liked = container.isLiked(trackId: id, context: modelContext)
        } else {
            liked = false
        }
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private static let placeholderLyrics: [LyricLine] = [
        LyricLine(id: 0, startTimeMs: 0, endTimeMs: 3000, text: "Synced lyrics ready"),
        LyricLine(
            id: 1,
            startTimeMs: 3100,
            endTimeMs: 7000,
            text: "Word by word highlighting",
            romanizedText: "YDS 2.3 · 3-tier karaoke",
            translatedText: "Live 6-provider fetcher arrives in Phase 5",
            words: [
                LyricWordTiming(id: 0, text: "Word", startTimeMs: 3100, endTimeMs: 3900),
                LyricWordTiming(id: 1, text: "by", startTimeMs: 3900, endTimeMs: 4400),
                LyricWordTiming(id: 2, text: "word", startTimeMs: 4400, endTimeMs: 5200),
                LyricWordTiming(id: 3, text: "highlighting", startTimeMs: 5200, endTimeMs: 7000)
            ]
        ),
        LyricLine(id: 2, startTimeMs: 7100, endTimeMs: 12000, text: "Dolby Atmos bypasses stereo EQ")
    ]
}
