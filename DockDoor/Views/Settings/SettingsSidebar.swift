import SwiftUI

enum SettingsSidebarRow: Identifiable, Equatable {
    case heading(SettingsTab.Section)
    case tab(SettingsTab)

    var id: String {
        switch self {
        case let .heading(section): "heading:\(section)"
        case let .tab(tab): tab.rawValue
        }
    }

    static let all: [SettingsSidebarRow] = [.tab(.general)] + SettingsTab.Section.allCases.flatMap { section in
        [.heading(section)] + SettingsTab.tabs(in: section).map(SettingsSidebarRow.tab)
    }

    static let tabs: [SettingsTab] = all.compactMap {
        if case let .tab(tab) = $0 { return tab }
        return nil
    }

    static func tab(movingBy offset: Int, from current: SettingsTab) -> SettingsTab? {
        guard let index = tabs.firstIndex(of: current), tabs.indices.contains(index + offset) else { return nil }
        return tabs[index + offset]
    }
}

struct SettingsSidebar: View {
    @Binding var selectedTab: SettingsTab
    let isSearching: Bool
    let showsOverview: Bool
    let selectOverview: () -> Void
    let select: (SettingsTab) -> Void
    @Namespace private var navigationSelection

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    Text("PRINCIPAL")
                        .font(.system(size: 10, weight: .semibold)).tracking(1.2)
                        .foregroundStyle(.secondary).padding(.leading, 9).padding(.bottom, 4)
                    SettingsSidebarTabRow(title: "Visão geral", symbol: "square.grid.2x2",
                                          isSelected: !isSearching && showsOverview,
                                          navigationSelection: navigationSelection, select: selectOverview)
                    ForEach(SettingsSidebarRow.all) { row in
                        switch row {
                        case let .heading(section):
                            Text(verbatim: section.localizedTitle)
                                .font(.system(size: 10, weight: .semibold))
                                .tracking(1.2)
                                .textCase(.uppercase)
                                .foregroundStyle(.secondary)
                                .padding(.top, 12)
                                .padding(.bottom, 4)
                                .padding(.leading, 8)
                        case let .tab(tab):
                            SettingsSidebarTabRow(title: tab.localizedTitle, symbol: tab.systemImage,
                                                  isSelected: !isSearching && !showsOverview && tab == selectedTab,
                                                  navigationSelection: navigationSelection) {
                                select(tab)
                            }
                            .id(tab.rawValue)
                        }
                    }
                }
                .padding(.horizontal, 1)
                .padding(.bottom, 8)
            }
            .onChange(of: selectedTab) { tab in
                proxy.scrollTo(tab.rawValue)
            }
        }
        .modifier(SidebarScrollEdgeModifier())
        .focusable()
        .modifier(FocusEffectDisabledModifier())
        .onMoveCommand { direction in
            let offset = switch direction {
            case .up: -1
            case .down: 1
            default: 0
            }
            guard offset != 0 else { return }
            if showsOverview {
                if offset > 0, let first = SettingsSidebarRow.tabs.first { select(first) }
            } else if let tab = SettingsSidebarRow.tab(movingBy: offset, from: selectedTab) {
                select(tab)
            } else if offset < 0 {
                selectOverview()
            }
        }
    }
}

private struct SettingsSidebarTabRow: View {
    let title: String
    let symbol: String
    let isSelected: Bool
    let navigationSelection: Namespace.ID
    let select: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @AnimationsEnabled private var showAnimations

    var body: some View {
        Button(action: select) {
            HStack(spacing: 9) {
                OrbitDockModuleIcon(symbol: symbol, size: 27)
                Text(verbatim: title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                Capsule().fill(OrbitDockOptics.accent(scheme))
                    .frame(width: 3, height: 17).opacity(isSelected ? 1 : 0)
            }
            .padding(7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if isSelected {
                    OrbitDockSurface(radius: 12, selected: true)
                        .matchedGeometryEffect(id: "orbit-dock-navigation", in: navigationSelection)
                }
            }
            .overlay {
                if isSelected && differentiateWithoutColor {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(.primary, lineWidth: 1.5)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(OrbitDockCardStyle(radius: 12))
        .animation(reduceMotion || !showAnimations ? nil : .spring(response: 0.29, dampingFraction: 0.88), value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct SidebarScrollEdgeModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            content
        }
    }
}

private struct FocusEffectDisabledModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 14.0, *) {
            content.focusEffectDisabled()
        } else {
            content
        }
    }
}
