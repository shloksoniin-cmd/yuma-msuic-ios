import SwiftUI
import YDS
import YumaCore

/// Signal quality pill displayed in the player header and mini-player metadata strip.
public struct AudioSignalBadgeView: View {
    public let badge: AudioSignalBadge

    public init(badge: AudioSignalBadge) {
        self.badge = badge
    }

    public var body: some View {
        HStack(spacing: 5) {
            Image(systemName: iconName)
                .font(.system(size: 10, weight: .semibold))
            Text(badge.rawValue)
                .font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(foregroundColor)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(backgroundTint, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(borderColor, lineWidth: YDSTokens.switchBorderWidth)
        )
        .accessibilityLabel("Audio format: \(badge.rawValue)")
    }

    private var iconName: String {
        switch badge {
        case .dolbyAtmos: return "dot.radiowaves.left.and.right"
        case .multichannelSpatial: return "waveform.circle.fill"
        case .hiResLossless: return "waveform"
        case .lossless: return "hifispeaker"
        case .aac: return "music.note"
        }
    }

    private var foregroundColor: Color {
        badge.isSpatial ? .white : .white.opacity(0.92)
    }

    private var backgroundTint: AnyShapeStyle {
        if badge == .dolbyAtmos {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color(red: 0.16, green: 0.34, blue: 0.78).opacity(0.62),
                        Color(red: 0.42, green: 0.22, blue: 0.74).opacity(0.62)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
        }
        return AnyShapeStyle(Color.white.opacity(0.12))
    }

    private var borderColor: Color {
        badge == .dolbyAtmos ? Color.white.opacity(0.32) : Color.white.opacity(0.16)
    }
}
