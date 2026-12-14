import SwiftUI

struct SettingsSliderRow<T: BinaryFloatingPoint>: View where T.Stride: BinaryFloatingPoint {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AnimationsEnabled private var showAnimations
    let title: LocalizedStringKey
    @Binding var value: T
    let range: ClosedRange<T>
    var defaultValue: T?
    var unit = ""
    var step: T.Stride = 1
    var decimals = 0
    var valueText: ((T) -> String)?
    var onEditingChanged: ((Bool) -> Void)?

    private var effectiveDecimals: Int {
        guard decimals == 0, Double(step) < 1 else { return decimals }
        return Double(step) < 0.1 ? 2 : 1
    }

    private var displayValue: String {
        if let valueText {
            return valueText(value)
        }
        return String(format: "%.\(effectiveDecimals)f", Double(value)) + unit
    }

    private var snappedValue: Binding<T> {
        Binding {
            value
        } set: { newValue in
            let stepSize = T(step)
            guard stepSize > 0 else { return value = newValue }
            let snapped = range.lowerBound + ((newValue - range.lowerBound) / stepSize).rounded() * stepSize
            value = min(max(snapped, range.lowerBound), range.upperBound)
        }
    }

    private var isModified: Bool {
        guard let defaultValue else { return false }
        return abs(Double(value) - Double(defaultValue)) > 0.01
    }

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                Slider(value: snappedValue, in: range) { isEditing in
                    onEditingChanged?(isEditing)
                }
                .labelsHidden()
                .frame(width: 180)

                Text(displayValue)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(OrbitDockOptics.accent(scheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: 72, alignment: .center)
                    .padding(.vertical, 5)
                    .background(OrbitDockSurface(radius: 8))

                SettingsResetButton(isModified: isModified) {
                    guard let defaultValue else { return }
                    withAnimation(reduceMotion || !showAnimations ? nil : .easeOut(duration: 0.16)) {
                        value = defaultValue
                    }
                }
                .frame(width: 16)
            }
        } label: {
            Text(title)
        }
    }
}
