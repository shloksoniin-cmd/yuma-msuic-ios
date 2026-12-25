import SwiftUI
import YDS

/// Floating `.ultraThinMaterial` capsule navigation dock ported from Android's `FloatingNavigationToolbar`.
/// Supports smooth spring tab switching and hide-on-scroll offset/scale transitions.
public struct FloatingNavigationToolbar<Tab: Hashable & Identifiable>: View {
    public let tabs: [Tab]
    @Binding public var selectedTab: Tab
    public let isVisible: Bool
    public let colors: YumaColorScheme
    public let titleForTab: (Tab) -> String
    public let iconForTab: (Tab) -> String

    @Namespace private var pillNamespace

    public init(
        tabs: [Tab],
        selectedTab: Binding<Tab>,
        isVisible: Bool = true,
        colors: YumaColorScheme,
        titleForTab: @escaping (Tab) -> String,
        iconForTab: @escaping (Tab) -> String
    ) {
        self.tabs = tabs
        self._selectedTab = selectedTab
        self.isVisible = isVisible
        self.colors = colors
        self.titleForTab = titleForTab
        self.iconForTab = iconForTab
    }

    public var body: some View {
        HStack(spacing: 4) {
            ForEach(tabs) { tab in
                let isActive = tab == selectedTab
                Button {
                    withAnimation(YumaMotion.liquidTabSpring) {
                        selectedTab = tab
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: iconForTab(tab))
                            .font(.system(size: 16, weight: .semibold))
                        if isActive {
                            Text(titleForTab(tab))
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                                .transition(.opacity.combined(with: .scale(scale: 0.9)))
                        }
                    }
                    .foregroundStyle(isActive ? colors.primary : colors.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background {
                        if isActive {
                            Capsule()
                                .fill(colors.primary.opacity(0.15))
                                .overlay(
                                    Capsule()
                                        .strokeBorder(colors.primary.opacity(0.32), lineWidth: 0.5)
                                )
                                .matchedGeometryEffect(id: "activeTabPill", in: pillNamespace)
                        }
                    }
                }
                .buttonStyle(YumaPressButtonStyle())
                .accessibilityLabel(titleForTab(tab))
            }
        }
        .padding(4)
        .frame(maxWidth: 392)
        .frame(height: YDSTokens.floatingToolbarHeight)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.22), Color.white.opacity(0.06)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: YDSTokens.glassBorderThickness
                )
        )
        .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
        .offset(y: isVisible ? 0 : 40)
        .scaleEffect(isVisible ? 1.0 : 0.85)
        .opacity(isVisible ? 1.0 : 0.0)
        .animation(YumaMotion.spatialStandard, value: isVisible)
    }
}
