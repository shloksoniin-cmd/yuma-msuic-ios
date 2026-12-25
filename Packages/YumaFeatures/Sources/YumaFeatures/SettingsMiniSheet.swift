import SwiftUI
import YDS
import YumaComponents
import YumaCore
import YumaPreferences

public struct SettingsMiniSheet: View {
    @ObservedObject var preferences: AppPreferences
    let colors: YumaColorScheme

    @Environment(\.dismiss) private var dismiss

    public var body: some View {
        NavigationStack {
            ZStack {
                YumaBackgroundView(style: .tonal, colors: colors)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Background Preset")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(colors.textSecondary)

                        Picker("Background", selection: $preferences.homeBackgroundStyle) {
                            ForEach(HomeBackgroundStyle.allCases) { style in
                                Text(style.displayName).tag(style)
                            }
                        }
                        .pickerStyle(.segmented)

                        VStack(spacing: YDSTokens.segmentGap) {
                            toggleRow("Pure Black OLED", isOn: $preferences.pureBlack, position: .first)
                            toggleRow("Dolby Atmos Passthrough", isOn: $preferences.spatialAtmosPassthrough, position: .middle)
                            toggleRow("Loudness Normalization", isOn: $preferences.audioNormalization, position: .middle)
                            toggleRow("Lossless Only (no AAC fallback)", isOn: $preferences.losslessOnly, position: .last)
                        }

                        Picker("Preferred Source", selection: $preferences.playbackSource) {
                            Text("FLAC (Lossless)").tag(PlaybackSource.flac)
                            Text("YouTube AAC").tag(PlaybackSource.ytMusic)
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(YDSTokens.screenHorizontalPadding)
                }
            }
            .navigationTitle("Appearance & Audio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>, position: YumaSegmentPosition) -> some View {
        HStack {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(colors.textPrimary)
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(colors.primary)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 56)
        .yumaGlassCard(position: position, colors: colors)
    }
}
