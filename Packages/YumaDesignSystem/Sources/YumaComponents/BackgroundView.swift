import SwiftUI
import YDS
import YumaPreferences
import YumaShaders

/// Trimmed background renderer supporting **only** the 3 approved presets:
/// `OFF`, `TONAL`, and `LAVA` (Metal `.colorEffect`).
public struct YumaBackgroundView: View {
    public let style: HomeBackgroundStyle
    public let colors: YumaColorScheme
    public let secondaryAccent: Color
    public let brightness: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        style: HomeBackgroundStyle,
        colors: YumaColorScheme,
        secondaryAccent: Color = Color(red: 0.45, green: 0.34, blue: 0.92),
        brightness: Double = 0.72
    ) {
        self.style = style
        self.colors = colors
        self.secondaryAccent = secondaryAccent
        self.brightness = brightness
    }

    public var body: some View {
        GeometryReader { proxy in
            switch style {
            case .off:
                colors.surface

            case .tonal:
                ZStack {
                    colors.surface
                    RadialGradient(
                        colors: [colors.primary.opacity(0.28 * brightness), .clear],
                        center: UnitPoint(x: 0.22, y: 0.08),
                        startRadius: 20,
                        endRadius: max(proxy.size.width, 430)
                    )
                    RadialGradient(
                        colors: [secondaryAccent.opacity(0.22 * brightness), .clear],
                        center: UnitPoint(x: 0.85, y: 0.24),
                        startRadius: 10,
                        endRadius: max(proxy.size.width * 0.9, 360)
                    )
                }

            case .lava:
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
                    let elapsed = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
                    colors.surface
                        .colorEffect(
                            YumaShaderLibrary.lavaBackground(
                                size: proxy.size,
                                time: reduceMotion ? 0 : elapsed,
                                brightness: brightness,
                                primary: colors.primary,
                                secondary: secondaryAccent
                            )
                        )
                }
            }
        }
        .ignoresSafeArea()
    }
}
