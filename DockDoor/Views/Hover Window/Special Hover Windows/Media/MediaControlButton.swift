
import Defaults
import SwiftUI

struct MediaControlButton: View {
    let systemName: String
    let isTitle: Bool
    let action: () -> Void
    var buttonDimension: CGFloat = 28

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AnimationsEnabled var showAnimations
    @State private var isHovering = false
    @State private var isPressed = false

    private var backgroundRadius: CGFloat { buttonDimension * 0.3 }

    private var label: String {
        switch systemName {
        case "play.fill": String(localized: "Play", comment: "Media control")
        case "pause.fill": String(localized: "Pause", comment: "Media control")
        case "backward.fill": String(localized: "Previous track", comment: "Media control")
        case "forward.fill": String(localized: "Next track", comment: "Media control")
        case "gobackward.15": String(localized: "Back 15 seconds", comment: "Media control")
        case "goforward.15": String(localized: "Forward 15 seconds", comment: "Media control")
        case let name where name.hasPrefix("quote.bubble"): String(localized: "Lyrics", comment: "Media control")
        default: ""
        }
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .symbolRenderingMode(.hierarchical)
                .font(isTitle ? .title : .body)
                .fontWeight(.semibold)
                .frame(width: buttonDimension, height: buttonDimension)
                .contentShape(RoundedRectangle(cornerRadius: backgroundRadius, style: .continuous))
                .symbolReplaceTransition()
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .background(
            RoundedRectangle(cornerRadius: backgroundRadius, style: .continuous)
                .fill(OrbitDockOptics.accent(scheme).opacity(isHovering ? 0.09 : 0))
                .padding(-3)
        )
        .scaleEffect(isPressed && showAnimations && !reduceMotion ? 0.985 : 1.0)
        .opacity(isPressed ? 0.86 : 1.0)
        .onHover { hovering in
            withAnimation(showAnimations && !reduceMotion ? .easeOut(duration: 0.16) : nil) { isHovering = hovering }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !isPressed {
                        withAnimation(showAnimations && !reduceMotion ? .easeOut(duration: 0.10) : nil) { isPressed = true }
                    }
                }
                .onEnded { _ in
                    withAnimation(showAnimations && !reduceMotion ? .easeOut(duration: 0.10) : nil) { isPressed = false }
                }
        )
    }
}
