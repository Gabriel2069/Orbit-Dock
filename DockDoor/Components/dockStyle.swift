import Defaults
import SwiftUI

enum CardRadius {
    static let innerPadding: Double = 6
    static let outerPadding: Double = 20
    static let fallback: Double = 8

    struct Resolved: Equatable {
        let card: Double
        let image: Double
        let container: Double

        init(uniform: Bool, base: Double, paddingMultiplier: Double) {
            guard uniform else {
                card = CardRadius.fallback
                image = CardRadius.fallback
                container = CardRadius.fallback
                return
            }
            card = base + CardRadius.innerPadding * paddingMultiplier
            image = max(0, card - CardRadius.innerPadding)
            container = base + CardRadius.outerPadding * paddingMultiplier
        }

        static func current() -> Resolved {
            Resolved(
                uniform: Defaults[.uniformCardRadius],
                base: Defaults[.previewCornerRadius],
                paddingMultiplier: Defaults[.globalPaddingMultiplier]
            )
        }
    }

    static func widgetContentPadding(_ base: CGFloat, cardRadius: Double) -> CGFloat {
        max(base, CGFloat(cardRadius) * 0.3 + 4.5)
    }

    static func switcherToolbarHorizontalPadding(uniformCardRadius: Bool) -> CGFloat {
        guard uniformCardRadius else { return 0 }
        return CGFloat(innerPadding / 2)
    }
}

struct DockStyleModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let backgroundAppearance: BackgroundAppearance
    let cornerRadius: Double
    let highlightColor: Color?
    let backgroundOpacity: CGFloat
    let outerPadding: CGFloat

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    glassBackground
                    if backgroundAppearance.customBackgroundColor == nil,
                       backgroundAppearance.style != .clear,
                       !backgroundAppearance.useOpaqueBackground,
                       !reduceTransparency, backgroundOpacity > 0 {
                        shape.fill(LinearGradient(colors: [
                            OrbitDockOptics.accent(scheme).opacity(0.10),
                            OrbitDockOptics.canvas(scheme).opacity(0.26)
                        ], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .opacity(backgroundOpacity)
                        .allowsHitTesting(false)
                    }
                    if let hc = highlightColor {
                        RadialGradient(colors: [hc, hc.opacity(0.15), .clear], center: .topLeading, startRadius: 0, endRadius: 240)
                            .opacity(0.2 * backgroundOpacity)
                    }
                }
                .clipShape(shape)
            }
            .padding(outerPadding)
    }

    /// The synthetic blur variant relies on the glass shader's own edge
    /// refraction as its border, so it skips `borderedBackground` (which
    /// insets the content and leaves an un-blurred gap) and uses an overlay
    /// stroke instead.
    @ViewBuilder
    private var glassBackground: some View {
        if #available(macOS 26.0, *), backgroundAppearance.usesModernGlass,
           let rim = LiquidGlass.borderGlass(activeAppearance: backgroundAppearance.glassRefraction)
        {
            BlurView(cornerRadius: cornerRadius, appearance: backgroundAppearance)
                .overlay {
                    Color.clear
                        .glassEffect(rim, in: shape)
                        .opacity(0.5)
                        .allowsHitTesting(false)
                }
                .opacity(backgroundOpacity)
        } else if backgroundAppearance.usesSyntheticBlur {
            BlurView(cornerRadius: cornerRadius, appearance: backgroundAppearance)
                .overlay {
                    shape.strokeBorder(
                        glassBorderGradient(opacity: backgroundAppearance.borderOpacity, scheme: scheme),
                        lineWidth: backgroundAppearance.borderWidth
                    )
                }
                .opacity(backgroundOpacity)
        } else {
            BlurView(cornerRadius: cornerRadius, appearance: backgroundAppearance)
                .borderedBackground(
                    glassBorderGradient(opacity: backgroundAppearance.borderOpacity, scheme: scheme),
                    lineWidth: backgroundAppearance.borderWidth,
                    shape: shape
                )
                .opacity(backgroundOpacity)
        }
    }
}

// Directional rim-light stroke that reads as lit glass rather than a flat
// outline. Stops match Docky's dock chrome at the default border opacity and
// scale together as the user's borderOpacity knob changes.
private func glassBorderGradient(opacity: CGFloat, scheme: ColorScheme) -> LinearGradient {
    let scale = max(0, min(1, opacity))
    let light = OrbitDockOptics.accent(scheme)
    return LinearGradient(stops: [
        .init(color: light.opacity(min(1, 2.1 * scale)), location: 0),
        .init(color: light.opacity(0.8 * scale), location: 0.46),
        .init(color: light.opacity(0.4 * scale), location: 0.70),
        .init(color: light.opacity(min(1, 1.5 * scale)), location: 1)
    ], startPoint: .topLeading, endPoint: .bottomTrailing)
}

extension View {
    func dockStyle(
        backgroundAppearance: BackgroundAppearance,
        cornerRadius: Double = CardRadius.Resolved.current().container,
        highlightColor: Color? = nil,
        backgroundOpacity: CGFloat = 1.0,
        outerPadding: CGFloat = HoverContainerPadding.dockStyleOuter
    ) -> some View {
        modifier(DockStyleModifier(
            backgroundAppearance: backgroundAppearance,
            cornerRadius: cornerRadius,
            highlightColor: highlightColor,
            backgroundOpacity: backgroundOpacity,
            outerPadding: outerPadding
        ))
    }
}


// Orbit Midnight 1.0: static optical layers, no extra backdrop capture.
enum OrbitDockOptics {
    static func canvas(_ s: ColorScheme) -> Color {
        s == .dark ? Color(red: 0.047, green: 0.063, blue: 0.106) : Color(red: 0.94, green: 0.96, blue: 0.98)
    }
    static func panel(_ s: ColorScheme) -> Color {
        s == .dark ? Color(red: 0.09, green: 0.13, blue: 0.19) : Color(red: 0.98, green: 0.985, blue: 0.995)
    }
    static func accent(_ s: ColorScheme) -> Color {
        s == .dark ? Color(red: 0.655, green: 0.788, blue: 0.965) : Color(red: 0.18, green: 0.35, blue: 0.57)
    }
    static func rim(_ s: ColorScheme, selected: Bool = false) -> LinearGradient {
        LinearGradient(stops: [
            .init(color: accent(s).opacity(selected ? 0.88 : 0.27), location: 0),
            .init(color: accent(s).opacity(0.12), location: 0.46),
            .init(color: accent(s).opacity(0.06), location: 0.70),
            .init(color: accent(s).opacity(selected ? 0.38 : 0.19), location: 1)
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct OrbitDockSurface: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let radius: CGFloat
    var selected = false
    var elevated = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(OrbitDockOptics.panel(scheme))
            if !reduceTransparency {
                shape.fill(LinearGradient(colors: [OrbitDockOptics.accent(scheme).opacity(selected ? 0.21 : 0.10), OrbitDockOptics.canvas(scheme).opacity(0.13)], startPoint: .topLeading, endPoint: .bottomTrailing))
                shape.fill(RadialGradient(colors: [.white.opacity(scheme == .dark ? 0.095 : 0.32), .clear], center: .topLeading, startRadius: 0, endRadius: 220))
                if elevated {
                    shape.inset(by: 1).strokeBorder(
                        LinearGradient(colors: [.white.opacity(scheme == .dark ? 0.12 : 0.65), .clear, .black.opacity(0.07)], startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1)
                }
            }
            shape.strokeBorder(OrbitDockOptics.rim(scheme, selected: selected), lineWidth: 1)
        }
        .shadow(color: .black.opacity(elevated && scheme == .dark && !reduceTransparency ? 0.20 : 0), radius: elevated ? 9 : 0, x: 0, y: 4)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct OrbitDockBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        ZStack {
            OrbitDockOptics.canvas(scheme)
            if !reduceTransparency {
                RadialGradient(colors: [OrbitDockOptics.accent(scheme).opacity(scheme == .dark ? 0.18 : 0.13), .clear], center: .topTrailing, startRadius: 10, endRadius: 520)
                RadialGradient(colors: [Color(red: 0.22, green: 0.27, blue: 0.51).opacity(scheme == .dark ? 0.24 : 0.07), .clear], center: .bottomLeading, startRadius: 0, endRadius: 480)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct OrbitDockSettingsButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    @AnimationsEnabled private var showAnimations
    @State private var hovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.medium))
            .padding(.horizontal, 11).padding(.vertical, 6)
            .background(OrbitDockSurface(radius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .fill(LinearGradient(colors: [.white.opacity(hovered && enabled ? 0.09 : 0), OrbitDockOptics.accent(scheme).opacity(hovered && enabled ? 0.035 : 0)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .allowsHitTesting(false)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(OrbitDockOptics.accent(scheme).opacity(hovered && enabled ? 0.55 : 0), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .scaleEffect(configuration.isPressed && !reduceMotion && showAnimations ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.86 : (enabled ? 1 : 0.5))
            .onHover { hovered = $0 }
            .animation(reduceMotion || !showAnimations ? nil : .easeOut(duration: 0.16), value: hovered)
            .animation(reduceMotion || !showAnimations ? nil : .easeOut(duration: 0.10), value: configuration.isPressed)
    }
}
