import SwiftUI
import YDS

/// YDS 2.3 static translucent segmented glass card (no runtime backdrop blur on lists).
public struct YumaGlassCardModifier: ViewModifier {
    let position: YumaSegmentPosition
    let colors: YumaColorScheme

    public func body(content: Content) -> some View {
        let shape = position.shape
        let alphas = position.borderAlphas

        content
            .background(colors.glassBackground, in: shape)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            colors.glassBorderBase.opacity(alphas.top),
                            colors.glassBorderBase.opacity(alphas.bottom)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: YDSTokens.glassBorderThickness
                )
            )
            .clipShape(shape)
    }
}

public struct YumaPressButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? YDSTokens.pressScale : 1.0)
            .animation(YumaMotion.pressSpring, value: configuration.isPressed)
    }
}

public extension View {
    /// Applies YDS 2.3 segmented glass fill and position-aware hairline outline.
    func yumaGlassCard(position: YumaSegmentPosition = .single, colors: YumaColorScheme) -> some View {
        modifier(YumaGlassCardModifier(position: position, colors: colors))
    }
}
