import SwiftUI
import YDS
import YumaShaders

/// Artwork-driven animated ambient gradient backdrop using the Metal `ambientBackdrop` shader.
public struct AmbientArtworkBackdrop: View {
    public let primaryTone: Color
    public let secondaryTone: Color
    public let deepTone: Color
    public let accentTone: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        primaryTone: Color = YDSTokens.defaultAccent,
        secondaryTone: Color = Color(red: 0.35, green: 0.25, blue: 0.72),
        deepTone: Color = Color(red: 0.05, green: 0.05, blue: 0.08),
        accentTone: Color = Color(red: 0.18, green: 0.52, blue: 0.78)
    ) {
        self.primaryTone = primaryTone
        self.secondaryTone = secondaryTone
        self.deepTone = deepTone
        self.accentTone = accentTone
    }

    public var body: some View {
        GeometryReader { proxy in
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
                let elapsed = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
                deepTone
                    .colorEffect(
                        YumaShaderLibrary.ambientBackdrop(
                            size: proxy.size,
                            time: reduceMotion ? 0 : elapsed,
                            seamLeft: primaryTone,
                            seamRight: secondaryTone,
                            deep: deepTone,
                            accent: accentTone
                        )
                    )
            }
        }
        .ignoresSafeArea()
    }
}

/// Shared rounded artwork image view with YDS hairline outline and graceful fallback.
public struct YumaArtworkView: View {
    public let url: URL?
    public let size: CGFloat
    public let cornerRadius: CGFloat
    public let tint: Color
    public let showGlow: Bool

    public init(
        url: URL?,
        size: CGFloat = 52,
        cornerRadius: CGFloat = 12,
        tint: Color = YDSTokens.defaultAccent,
        showGlow: Bool = false
    ) {
        self.url = url
        self.size = size
        self.cornerRadius = cornerRadius
        self.tint = tint
        self.showGlow = showGlow
    }

    public var body: some View {
        ZStack {
            if showGlow {
                artworkContent
                    .scaleEffect(1.06)
                    .saturation(1.25)
                    .blur(radius: 26)
                    .opacity(0.65)
            }

            artworkContent
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7)
                )
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder
    private var artworkContent: some View {
        if let url = url {
            AsyncImage(url: url) { phase in
                switch phase {
                case let .success(image):
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                default:
                    placeholder
                }
            }
            .frame(width: size, height: size)
        } else {
            placeholder
                .frame(width: size, height: size)
        }
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [tint.opacity(0.45), tint.opacity(0.18)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(
                Image(systemName: "music.note")
                    .font(.system(size: max(14, size * 0.34), weight: .semibold))
                    .foregroundStyle(.white.opacity(0.82))
            )
    }
}
