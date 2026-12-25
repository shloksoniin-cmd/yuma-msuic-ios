import SwiftUI
import YDS
import YumaLyrics

/// Apple Music–style word-synced lyrics scaffold matching Android's `YumaKaraokeView`.
/// Phase 5 adds the 6 live providers, staggered physics scrolling, romanization, and AI translation.
public struct YumaKaraokeView: View {
    public let lines: [LyricLine]
    public let currentTimeMs: Int
    public let showRomanization: Bool
    public let showTranslation: Bool

    public init(
        lines: [LyricLine],
        currentTimeMs: Int,
        showRomanization: Bool = true,
        showTranslation: Bool = true
    ) {
        self.lines = lines
        self.currentTimeMs = currentTimeMs
        self.showRomanization = showRomanization
        self.showTranslation = showTranslation
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(lines) { line in
                    let isActive = currentTimeMs >= line.startTimeMs && currentTimeMs <= line.endTimeMs
                    let distance = lineDistance(for: line)

                    VStack(alignment: .leading, spacing: 4) {
                        wordSweepLine(line, isActive: isActive)
                            .font(.system(size: isActive ? 26 : 22, weight: .bold))

                        if showRomanization, let romanized = line.romanizedText, !romanized.isEmpty {
                            Text(romanized)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.white.opacity(isActive ? 0.78 : 0.42))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Color.white.opacity(0.05), in: Capsule())
                        }

                        if showTranslation, let translated = line.translatedText, !translated.isEmpty {
                            Text(translated)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.white.opacity(isActive ? 0.85 : 0.45))
                        }
                    }
                    .scaleEffect(isActive ? 1.0 : 0.96, anchor: .leading)
                    .opacity(opacity(forDistance: distance))
                    .blur(radius: isActive ? 0 : min(CGFloat(distance) * 1.1, 3.2))
                    .animation(YumaMotion.spatialStandard, value: isActive)
                }
            }
            .padding(.horizontal, YDSTokens.screenHorizontalPadding)
            .padding(.vertical, 24)
        }
    }

    @ViewBuilder
    private func wordSweepLine(_ line: LyricLine, isActive: Bool) -> some View {
        if line.words.isEmpty {
            Text(line.text)
                .foregroundStyle(.white.opacity(isActive ? 1.0 : 0.38))
        } else {
            let combined = line.words.reduce(Text("")) { partial, word in
                let lit = isActive && currentTimeMs >= word.startTimeMs
                return partial + Text(word.text + " ")
                    .foregroundColor(lit ? .white : .white.opacity(isActive ? 0.42 : 0.30))
            }
            combined
        }
    }

    private func lineDistance(for line: LyricLine) -> Int {
        guard let activeIndex = lines.firstIndex(where: { currentTimeMs >= $0.startTimeMs && currentTimeMs <= $0.endTimeMs }),
              let index = lines.firstIndex(where: { $0.id == line.id }) else {
            return 2
        }
        return abs(index - activeIndex)
    }

    private func opacity(forDistance distance: Int) -> Double {
        switch distance {
        case 0: return 1.0
        case 1: return 0.72
        case 2: return 0.48
        default: return 0.30
        }
    }
}
