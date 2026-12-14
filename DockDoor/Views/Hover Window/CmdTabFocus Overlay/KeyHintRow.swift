import SwiftUI

struct KeyHintRow: View {
    let keys: [String]
    let description: String
    let titleColor: Color
    let textColor: Color

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(keys, id: \.self) { key in
                    KeyCap(label: key, titleColor: titleColor)
                }
            }
            Text(description)
                .font(.body)
                .foregroundStyle(textColor)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(keys.joined()) — \(description)"))
    }
}

struct HintRow: View {
    let symbol: String
    let description: String
    let titleColor: Color
    let textColor: Color

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(titleColor)
            Text(description)
                .font(.body)
                .foregroundStyle(textColor)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(description)"))
    }
}

struct KeyCap: View {
    let label: String
    let titleColor: Color

    var body: some View {
        Text(label)
            .font(.system(.subheadline, design: .monospaced).weight(.semibold))
            .padding(.vertical, 4)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(LinearGradient(colors: [titleColor.opacity(0.17), titleColor.opacity(0.06)], startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [titleColor.opacity(0.46), titleColor.opacity(0.16)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            )
            .foregroundStyle(titleColor)
    }
}
