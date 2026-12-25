import SwiftUI

/// Yuma Design System (YDS 2.3) foundations ported from `docs/design/YDS.md` & `:designsystem`.
public enum YDSTokens {
    // Default seed (#ED5564)
    public static let defaultAccent = Color(red: 237.0 / 255.0, green: 85.0 / 255.0, blue: 100.0 / 255.0)
    public static let fallbackExtractionSeed = Color(red: 29.0 / 255.0, green: 185.0 / 255.0, blue: 84.0 / 255.0)

    // Spacing
    public static let spaceXS: CGFloat = 4
    public static let spaceS: CGFloat = 8
    public static let spaceM: CGFloat = 12
    public static let spaceL: CGFloat = 16
    public static let spaceXL: CGFloat = 24
    public static let segmentGap: CGFloat = 3
    public static let sectionSpacing: CGFloat = 12
    public static let screenHorizontalPadding: CGFloat = 16

    // Radii
    public static let segmentedCornerSmall: CGFloat = 6
    public static let radiusS: CGFloat = 8
    public static let radiusM: CGFloat = 12
    public static let radiusL: CGFloat = 16
    public static let segmentedCornerLarge: CGFloat = 22
    public static let dialogCornerRadius: CGFloat = 22
    public static let radiusXL: CGFloat = 24
    public static let bottomSheetCornerRadius: CGFloat = 28
    public static let navigationBarCornerRadius: CGFloat = 28

    // Strokes & Heights
    public static let glassBorderThickness: CGFloat = 0.7
    public static let switchBorderWidth: CGFloat = 0.5
    public static let floatingToolbarHeight: CGFloat = 56
    public static let miniPlayerHeight: CGFloat = 64
    public static let preferenceRowMinHeight: CGFloat = 68

    // Alphas
    public static let alphaDisabled: Double = 0.38
    public static let rowDisabledAlpha: Double = 0.5
    public static let pressScale: CGFloat = 0.96
    public static let scrimMaxAlpha: Double = 0.55
    public static let backdropRecessionScale: CGFloat = 0.92
}

public enum YumaMotion {
    public static let spatialSnappy: Animation = .spring(response: 0.24, dampingFraction: 0.62)
    public static let spatialStandard: Animation = .spring(response: 0.32, dampingFraction: 0.78)
    public static let spatialGentle: Animation = .spring(response: 0.39, dampingFraction: 0.88)
    public static let pressSpring: Animation = .spring(response: 0.26, dampingFraction: 0.60)
    public static let sheetSpring: Animation = .spring(response: 0.34, dampingFraction: 0.92)
    public static let gooSpring: Animation = .spring(response: 0.42, dampingFraction: 0.52)
    public static let liquidTabSpring: Animation = .spring(response: 0.34, dampingFraction: 0.72)
}

public enum YumaSegmentPosition: Equatable, Sendable {
    case single
    case first
    case middle
    case last

    public static func from(index: Int, count: Int) -> YumaSegmentPosition {
        if count <= 1 { return .single }
        if index <= 0 { return .first }
        if index >= count - 1 { return .last }
        return .middle
    }

    public var borderAlphas: (top: Double, bottom: Double) {
        switch self {
        case .single: return (0.20, 0.04)
        case .first: return (0.20, 0.08)
        case .middle: return (0.08, 0.08)
        case .last: return (0.08, 0.04)
        }
    }

    public var shape: UnevenRoundedRectangle {
        let large = YDSTokens.segmentedCornerLarge
        let small = YDSTokens.segmentedCornerSmall
        switch self {
        case .single:
            return UnevenRoundedRectangle(
                topLeadingRadius: large,
                bottomLeadingRadius: large,
                bottomTrailingRadius: large,
                topTrailingRadius: large,
                style: .continuous
            )
        case .first:
            return UnevenRoundedRectangle(
                topLeadingRadius: large,
                bottomLeadingRadius: small,
                bottomTrailingRadius: small,
                topTrailingRadius: large,
                style: .continuous
            )
        case .middle:
            return UnevenRoundedRectangle(
                topLeadingRadius: small,
                bottomLeadingRadius: small,
                bottomTrailingRadius: small,
                topTrailingRadius: small,
                style: .continuous
            )
        case .last:
            return UnevenRoundedRectangle(
                topLeadingRadius: small,
                bottomLeadingRadius: large,
                bottomTrailingRadius: large,
                topTrailingRadius: small,
                style: .continuous
            )
        }
    }
}

public struct YumaColorScheme: Equatable, Sendable {
    public let primary: Color
    public let surface: Color
    public let glassBackground: Color
    public let glassBorderBase: Color
    public let sheetBackground: Color
    public let sheetSurfaceElevated: Color
    public let textPrimary: Color
    public let textSecondary: Color

    public static func make(
        primary: Color = YDSTokens.defaultAccent,
        colorScheme: ColorScheme,
        pureBlack: Bool = false
    ) -> YumaColorScheme {
        if colorScheme == .dark {
            let baseSurface = pureBlack ? Color.black : Color(red: 0.07, green: 0.07, blue: 0.09)
            let matte = pureBlack
                ? Color(red: 0.06, green: 0.05, blue: 0.06)
                : Color(red: 0.12, green: 0.12, blue: 0.14)
            return YumaColorScheme(
                primary: primary,
                surface: baseSurface,
                glassBackground: matte.opacity(pureBlack ? 0.72 : 0.68),
                glassBorderBase: Color.white,
                sheetBackground: pureBlack ? Color(red: 0.08, green: 0.08, blue: 0.10) : Color(red: 0.11, green: 0.11, blue: 0.13),
                sheetSurfaceElevated: Color(red: 0.16, green: 0.16, blue: 0.19),
                textPrimary: .white,
                textSecondary: Color.white.opacity(0.66)
            )
        } else {
            return YumaColorScheme(
                primary: primary,
                surface: Color(red: 0.945, green: 0.945, blue: 0.937),
                glassBackground: Color(red: 0.90, green: 0.90, blue: 0.91).opacity(0.80),
                glassBorderBase: Color(red: 0.75, green: 0.78, blue: 0.82),
                sheetBackground: Color(red: 0.96, green: 0.96, blue: 0.97),
                sheetSurfaceElevated: .white,
                textPrimary: Color(red: 0.08, green: 0.08, blue: 0.10),
                textSecondary: Color(red: 0.08, green: 0.08, blue: 0.10).opacity(0.65)
            )
        }
    }
}
