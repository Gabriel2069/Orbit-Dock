import SwiftUI

private struct OrbitDockSettingsTabKey: EnvironmentKey {
    static let defaultValue: SettingsTab? = nil
}

extension EnvironmentValues {
    var orbitDockSettingsTab: SettingsTab? {
        get { self[OrbitDockSettingsTabKey.self] }
        set { self[OrbitDockSettingsTabKey.self] = newValue }
    }
}

struct SettingsFormView<Content: View, Header: View>: View {
    @Environment(\.settingsScrollTarget) private var scrollTarget
    @Environment(\.orbitDockSettingsTab) private var settingsTab
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let content: Content
    let header: Header

    init(@ViewBuilder content: () -> Content, @ViewBuilder pinnedHeader: () -> Header) {
        self.content = content()
        header = pinnedHeader()
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let settingsTab {
                        OrbitDockModuleIntro(tab: settingsTab)
                    }
                    if Header.self != EmptyView.self {
                        header
                            .frame(maxWidth: .infinity)
                            .padding(12)
                            .background(OrbitDockSurface(radius: 19))
                            .allowsHitTesting(false)
                    }
                    content
                }
                .padding(.horizontal, 26).padding(.top, 24).padding(.bottom, 28)
                .frame(maxWidth: 860)
                .frame(maxWidth: .infinity, alignment: .top)
                .font(.system(size: 13))
                .toggleStyle(.switch)
                .pickerStyle(.menu)
            }
            .modifier(SoftTopScrollEdge())
            .onChange(of: scrollTarget) { target in
                guard let target else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.26)) {
                        proxy.scrollTo(target, anchor: .center)
                    }
                }
            }
            .onAppear {
                guard let target = scrollTarget else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.26)) {
                        proxy.scrollTo(target, anchor: .center)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension SettingsFormView where Header == EmptyView {
    init(@ViewBuilder content: () -> Content) {
        self.init(content: content, pinnedHeader: { EmptyView() })
    }
}

private struct SoftTopScrollEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            content
        }
    }
}

struct SettingsSection<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.orbitDockSettingsTab) private var tab
    let title: LocalizedStringKey
    let footer: LocalizedStringKey?
    let symbol: String?
    let content: Content

    init(_ title: LocalizedStringKey, footer: LocalizedStringKey? = nil, symbol: String? = nil,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.symbol = symbol
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                OrbitDockModuleIcon(symbol: symbol ?? tab?.systemImage ?? "slider.horizontal.3", size: 33)
                Text(title).font(.headline)
                Spacer(minLength: 0)
            }
            Rectangle()
                .fill(LinearGradient(colors: [OrbitDockOptics.accent(scheme).opacity(0.27), OrbitDockOptics.accent(scheme).opacity(0.04)], startPoint: .leading, endPoint: .trailing))
                .frame(height: 1).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 17) {
                content
            }
            .font(.system(size: 13))
            .frame(maxWidth: .infinity, alignment: .leading)
            if let footer {
                Text(footer).font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OrbitDockSurface(radius: 19))
    }
}

struct OrbitDockSettingsNotice<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        content
            .padding(17)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(OrbitDockSurface(radius: 19))
    }
}

struct SettingsButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button(configuration).buttonStyle(OrbitDockSettingsButtonStyle())
    }
}

extension PrimitiveButtonStyle where Self == SettingsButtonStyle {
    static var settings: SettingsButtonStyle {
        SettingsButtonStyle()
    }
}

struct SettingsResetButton: View {
    let isModified: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.counterclockwise")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help("Reset to default")
        .accessibilityLabel("Reset to default")
        .opacity(isModified ? 1 : 0)
        .disabled(!isModified)
    }
}
