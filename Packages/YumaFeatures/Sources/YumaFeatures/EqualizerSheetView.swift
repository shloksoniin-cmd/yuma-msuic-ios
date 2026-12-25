import SwiftUI
import YDS
import YumaAudioDSP
import YumaAudioEngine
import YumaComponents

public struct EqualizerSheetView: View {
    @ObservedObject var playback: PlaybackController
    let colors: YumaColorScheme

    @Environment(\.dismiss) private var dismiss
    @State private var draftState: EQState = EQState()
    @State private var customPresetName: String = ""
    @State private var showSaveCustom = false

    public init(playback: PlaybackController, colors: YumaColorScheme) {
        self.playback = playback
        self.colors = colors
    }

    private var isAtmosBypassed: Bool {
        playback.activeRoute == .avPlayerSpatialPassthrough
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                YumaBackgroundView(style: .tonal, colors: colors)

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if isAtmosBypassed {
                            atmosBypassBanner
                        }

                        toggleCard
                        presetPicker
                        preampCard
                        bandSlidersCard
                    }
                    .padding(.horizontal, YDSTokens.screenHorizontalPadding)
                    .padding(.vertical, 12)
                }
            }
            .navigationTitle("10-Band EQ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Save Custom") {
                        showSaveCustom = true
                    }
                    .disabled(isAtmosBypassed)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Save Custom Preset", isPresented: $showSaveCustom) {
                TextField("Preset name", text: $customPresetName)
                Button("Save") {
                    let trimmed = customPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    let custom = EQPreset.custom(
                        name: trimmed,
                        preampDb: draftState.preampDb,
                        bandGainsDb: draftState.bandGainsDb
                    )
                    draftState.customPresets.append(custom)
                    draftState.selectedPresetId = custom.id
                    customPresetName = ""
                    pushState()
                }
                Button("Cancel", role: .cancel) { customPresetName = "" }
            }
            .onAppear {
                draftState = playback.stereoEngine.eqState
            }
        }
    }

    private var atmosBypassBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.title3)
                .foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 2) {
                Text("Bypassed for Dolby Atmos")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                Text("Spatial Audio passthrough routes directly through AVPlayer without stereo EQ processing.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.82))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.16, green: 0.34, blue: 0.78).opacity(0.55),
                    Color(red: 0.42, green: 0.22, blue: 0.74).opacity(0.55)
                ],
                startPoint: .leading,
                endPoint: .trailing
            ),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.7)
        )
    }

    private var toggleCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Equalizer & PeakLimiter")
                    .font(.headline)
                    .foregroundStyle(colors.textPrimary)
                Text("Prevents clipping on boosted bass bands")
                    .font(.caption)
                    .foregroundStyle(colors.textSecondary)
            }
            Spacer()
            Toggle("", isOn: $draftState.isEnabled)
                .labelsHidden()
                .tint(colors.primary)
                .disabled(isAtmosBypassed)
                .onChange(of: draftState.isEnabled) { _, _ in pushState() }
        }
        .padding(16)
        .yumaGlassCard(position: .single, colors: colors)
    }

    private var presetPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Presets")
                .font(.caption.weight(.semibold))
                .foregroundStyle(colors.textSecondary)
                .padding(.horizontal, 4)

            let allPresets = EQPreset.builtInPresets + draftState.customPresets
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(allPresets) { preset in
                        let selected = draftState.selectedPresetId == preset.id
                        Button {
                            draftState.apply(preset)
                            pushState()
                        } label: {
                            Text(preset.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(selected ? .white : colors.textPrimary)
                                .padding(.horizontal, 14)
                                .frame(height: 36)
                                .background(
                                    selected ? colors.primary : colors.glassBackground,
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(Color.white.opacity(selected ? 0.25 : 0.14), lineWidth: 0.7)
                                )
                        }
                        .buttonStyle(YumaPressButtonStyle())
                        .disabled(isAtmosBypassed)
                    }
                }
            }
        }
    }

    private var preampCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Preamp")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(colors.textPrimary)
                Spacer()
                Text(String(format: "%+.1f dB", draftState.preampDb))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(colors.textSecondary)
            }
            Slider(
                value: Binding(
                    get: { Double(draftState.preampDb) },
                    set: {
                        draftState.preampDb = Float($0)
                        draftState.selectedPresetId = "custom"
                        pushState()
                    }
                ),
                in: Double(EQConstants.minGainDb)...Double(EQConstants.maxGainDb),
                step: 0.5
            )
            .tint(colors.primary)
            .disabled(isAtmosBypassed || !draftState.isEnabled)
        }
        .padding(16)
        .yumaGlassCard(position: .single, colors: colors)
        .opacity(isAtmosBypassed ? 0.55 : 1.0)
    }

    private var bandSlidersCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Frequency Bands (31–16k Hz)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(colors.textSecondary)

            ForEach(0..<EQConstants.standardFrequenciesHz.count, id: \.self) { index in
                let freq = EQConstants.standardFrequenciesHz[index]
                let gain = index < draftState.bandGainsDb.count ? draftState.bandGainsDb[index] : 0
                HStack(spacing: 12) {
                    Text(formatFrequency(freq))
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(colors.textPrimary)
                        .frame(width: 48, alignment: .leading)

                    Slider(
                        value: Binding(
                            get: { Double(gain) },
                            set: {
                                if index < draftState.bandGainsDb.count {
                                    draftState.bandGainsDb[index] = Float($0)
                                    draftState.selectedPresetId = "custom"
                                    pushState()
                                }
                            }
                        ),
                        in: Double(EQConstants.minGainDb)...Double(EQConstants.maxGainDb),
                        step: 0.5
                    )
                    .tint(colors.primary)
                    .disabled(isAtmosBypassed || !draftState.isEnabled)

                    Text(String(format: "%+.1f", gain))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(colors.textSecondary)
                        .frame(width: 38, alignment: .trailing)
                }
            }
        }
        .padding(16)
        .yumaGlassCard(position: .single, colors: colors)
        .opacity(isAtmosBypassed ? 0.55 : 1.0)
    }

    private func pushState() {
        playback.stereoEngine.applyEQ(draftState)
    }

    private func formatFrequency(_ hz: Float) -> String {
        if hz >= 1000 {
            let khz = Int(hz / 1000)
            return "\(khz) kHz"
        }
        return "\(Int(hz)) Hz"
    }
}
