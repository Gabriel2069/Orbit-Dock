
import Defaults
import SwiftUI

struct SharedHoverAppTitle: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let appName: String
    let appIcon: NSImage?
    let hoveringAppIcon: Bool
    let backgroundAppearance: BackgroundAppearance
    @Default(.showAppName) var showAppTitleData
    @Default(.showAppIconOnly) var showAppIconOnly
    @Default(.appNameStyle) var appNameStyle
    @AnimationsEnabled var showAnimations

    var body: some View {
        if showAppTitleData {
            Group {
                switch appNameStyle {
                case .default:
                    HStack(alignment: .center) {
                        if let appIcon {
                            Image(nsImage: appIcon)
                                .resizable()
                                .scaledToFit()
                                .zIndex(1)
                                .frame(width: 24, height: 24)
                        } else { ProgressView().controlSize(.small).frame(width: 24, height: 24) }
                        hoverTitleLabelView()
                            .animation(nil, value: hoveringAppIcon)
                    }
                    .globalPadding(.top, 12)
                    .globalPadding(.leading, 20)
                    .animation(showAnimations && !reduceMotion ? .easeOut(duration: 0.16) : nil, value: hoveringAppIcon)

                case .shadowed:
                    HStack(spacing: 2) {
                        if let appIcon {
                            Image(nsImage: appIcon)
                                .resizable()
                                .scaledToFit()
                                .zIndex(1)
                                .frame(width: 24, height: 24)
                        } else { ProgressView().controlSize(.small).frame(width: 24, height: 24) }
                        hoverTitleLabelView()
                            .animation(nil, value: hoveringAppIcon)
                    }
                    .padding(EdgeInsets(top: -11.5, leading: 15, bottom: -1.5, trailing: 1.5))
                    .animation(showAnimations && !reduceMotion ? .easeOut(duration: 0.16) : nil, value: hoveringAppIcon)

                case .popover:
                    HStack {
                        Spacer()
                        HStack(alignment: .center, spacing: 2) {
                            if let appIcon {
                                Image(nsImage: appIcon)
                                    .resizable()
                                    .scaledToFit()
                                    .zIndex(1)
                                    .frame(width: 24, height: 24)
                            } else { ProgressView().controlSize(.small).frame(width: 24, height: 24) }
                            hoverTitleLabelView()
                                .animation(nil, value: hoveringAppIcon)
                        }
                        .padding(.vertical, 5)
                        .padding(.horizontal, 10)
                        .dockStyle(backgroundAppearance: backgroundAppearance, cornerRadius: 10)
                        Spacer()
                    }
                    .offset(y: -30)
                    .animation(showAnimations && !reduceMotion ? .easeOut(duration: 0.16) : nil, value: hoveringAppIcon)
                }
            }
            .contentShape(Rectangle())
        }
    }

    @ViewBuilder
    private func hoverTitleLabelView() -> some View {
        if !showAppIconOnly {
            let trimmedAppName = appName.trimmingCharacters(in: .whitespaces)
            let baseText = Text(verbatim: trimmedAppName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.primary)
            switch appNameStyle {
            case .shadowed:
                baseText
                    .background {
                        Capsule()
                            .fill(OrbitDockOptics.panel(scheme).opacity(0.88))
                            .overlay(Capsule().strokeBorder(OrbitDockOptics.rim(scheme), lineWidth: 1))
                            .padding(.horizontal, -8)
                            .padding(.vertical, -3)
                            .allowsHitTesting(false)
                    }
            case .default, .popover:
                baseText
            }
        }
    }
}
