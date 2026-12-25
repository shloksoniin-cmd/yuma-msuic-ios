import SwiftUI

public enum YumaShaderLibrary {
    public static func lavaBackground(
        size: CGSize,
        time: TimeInterval,
        brightness: Double = 0.7,
        tilt: CGPoint = .zero,
        primary: Color,
        secondary: Color
    ) -> Shader {
        ShaderLibrary.bundle(.module).lavaBackground(
            .float(Float(size.width)),
            .float(Float(size.height)),
            .float(Float(time)),
            .float(Float(brightness)),
            .float(Float(tilt.x)),
            .float(Float(tilt.y)),
            .color(primary),
            .color(secondary)
        )
    }

    public static func ambientBackdrop(
        size: CGSize,
        time: TimeInterval,
        seamLeft: Color,
        seamRight: Color,
        deep: Color,
        accent: Color
    ) -> Shader {
        ShaderLibrary.bundle(.module).ambientBackdrop(
            .float(Float(size.width)),
            .float(Float(size.height)),
            .float(Float(time)),
            .color(seamLeft),
            .color(seamRight),
            .color(deep),
            .color(accent)
        )
    }
}
