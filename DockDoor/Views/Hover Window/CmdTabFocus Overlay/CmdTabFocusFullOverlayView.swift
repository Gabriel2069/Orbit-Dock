import Carbon
import Defaults
import SwiftUI

struct CmdTabFocusFullOverlayView: View {
    @Environment(\.colorScheme) private var colorScheme

    private var overlayColor: Color { OrbitDockOptics.canvas(colorScheme).opacity(0.72) }
    private var titleColor: Color { OrbitDockOptics.accent(colorScheme) }
    private var textColor: Color { colorScheme == .dark ? .white.opacity(0.9) : .black.opacity(0.85) }

    var body: some View {
        ZStack {
            overlayColor
            VStack(alignment: .center, spacing: 14) {
                Text("Focus and use previews")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(titleColor)

                KeyHintRow(
                    keys: [
                        "⌘",
                        KeyboardLabel.localizedKey(for: Defaults[.cmdTabCycleKey]),
                    ],
                    description: String(localized: "Cycle through previews (Shift to reverse)"),
                    titleColor: titleColor,
                    textColor: textColor
                )

                Divider()
                    .overlay(titleColor.opacity(0.25))
                    .padding(.horizontal, 24)

                HintRow(symbol: "arrow.left.and.right", description: String(localized: "Move between windows"), titleColor: titleColor, textColor: textColor)
                HintRow(symbol: "arrow.down", description: String(localized: "Clear focus"), titleColor: titleColor, textColor: textColor)
            }
            .multilineTextAlignment(.center)
            .padding(.vertical, 20)
            .padding(.horizontal, 24)
            .background(OrbitDockSurface(radius: 19))
        }
    }
}
