import SwiftUI
import YDS
import YumaAudioEngine
import YumaComponents

public struct QueueSheetView: View {
    @ObservedObject var playback: PlaybackController
    let colors: YumaColorScheme

    @Environment(\.dismiss) private var dismiss

    public init(playback: PlaybackController, colors: YumaColorScheme) {
        self.playback = playback
        self.colors = colors
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                YumaBackgroundView(style: .tonal, colors: colors)

                if playback.queue.isEmpty {
                    Text("Queue is empty")
                        .font(.subheadline)
                        .foregroundStyle(colors.textSecondary)
                } else {
                    List {
                        ForEach(Array(playback.queue.items.enumerated()), id: \.element.id) { index, track in
                            let isCurrent = index == playback.queue.currentIndex
                            Button {
                                Task {
                                    await playback.playQueue(playback.queue.items, startIndex: index)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    YumaArtworkView(url: track.artworkURL, size: 44, cornerRadius: 8, tint: colors.primary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(track.title)
                                            .font(.subheadline.weight(isCurrent ? .bold : .medium))
                                            .foregroundStyle(isCurrent ? colors.primary : colors.textPrimary)
                                            .lineLimit(1)
                                        Text(track.artist)
                                            .font(.caption)
                                            .foregroundStyle(colors.textSecondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if isCurrent {
                                        Image(systemName: "waveform")
                                            .foregroundStyle(colors.primary)
                                    }
                                }
                            }
                            .listRowBackground(Color.clear)
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("Up Next")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 12) {
                        Button {
                            playback.toggleShuffle()
                        } label: {
                            Image(systemName: "shuffle")
                                .foregroundStyle(playback.queue.shuffleEnabled ? colors.primary : colors.textSecondary)
                        }
                        Button {
                            playback.cycleRepeatMode()
                        } label: {
                            Image(systemName: playback.queue.repeatMode == .one ? "repeat.1" : "repeat")
                                .foregroundStyle(playback.queue.repeatMode != .off ? colors.primary : colors.textSecondary)
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
