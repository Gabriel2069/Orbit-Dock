import Cocoa
import Defaults
import SwiftUI

class SettingsManager: NSObject, ObservableObject {
    private var settingsWindowController: NSWindowController?
    private var updaterState: UpdaterState

    init(updaterState: UpdaterState) {
        self.updaterState = updaterState
        super.init()
    }

    func close() {
        settingsWindowController?.close()
    }

    func showSettings() {
        if settingsWindowController == nil {
            let settingsView = SettingsView(updaterState: updaterState)
            let hostingController = NSHostingController(rootView: settingsView)
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 980, height: 710),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.minSize = NSSize(width: 900, height: 560)

            window.contentViewController = hostingController
            window.isReleasedWhenClosed = true

            window.delegate = self
            window.title = "Orbit Dock"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true

            settingsWindowController = NSWindowController(window: window)
            installMainMenuIfNeeded()
        }

        settingsWindowController?.showWindow(nil)
        settingsWindowController?.window?.center()
        NSApp.activate(ignoringOtherApps: true)

        DispatchQueue.main.async {
            Task { await WindowUtil.updateNewWindowsForApp(.current) }
        }
    }

    private func installMainMenuIfNeeded() {
        guard NSApp.mainMenu == nil else { return }
        let mainMenu = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Encerrar Orbit Dock", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        mainMenu.addItem(NSMenuItem(submenu: appMenu))

        let editMenu = NSMenu(title: String(localized: "Edit"))
        editMenu.addItem(withTitle: String(localized: "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: String(localized: "Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: String(localized: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: String(localized: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: String(localized: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: String(localized: "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        mainMenu.addItem(NSMenuItem(submenu: editMenu))

        let windowMenu = NSMenu(title: String(localized: "Window"))
        windowMenu.addItem(withTitle: String(localized: "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: String(localized: "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        mainMenu.addItem(NSMenuItem(submenu: windowMenu))

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }
}

private extension NSMenuItem {
    convenience init(submenu: NSMenu) {
        self.init(title: submenu.title, action: nil, keyEquivalent: "")
        self.submenu = submenu
    }
}

extension SettingsManager: NSWindowDelegate {
    func windowDidBecomeKey(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    func windowWillClose(_ notification: Notification) {
        let pid = ProcessInfo.processInfo.processIdentifier
        WindowUtil.purgeAppCache(with: pid)
        DispatchQueue.main.asyncAfter(deadline: .now() + 11) { [weak self] in
            if self?.settingsWindowController == nil {
                WindowUtil.purgeAppCache(with: pid)
            }
        }
        settingsWindowController?.window?.contentViewController = nil
        settingsWindowController = nil
        SettingsMockPreview.releaseCaches()
        NSApp.setActivationPolicy(.accessory)
    }
}

struct SettingsView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AnimationsEnabled private var showAnimations
    @Default(.enableDockPreviews) private var dockPreviews
    @Default(.enableWindowSwitcher) private var windowSwitcher
    @Default(.enableCmdTabEnhancements) private var cmdTab
    @State private var selectedTab = SettingsTab.general
    @State private var showsOverview = true
    @StateObject private var searchEngine = SettingsSearchEngine()
    @State private var scrollTarget: String?
    @FocusState private var isSearchFieldFocused: Bool
    @ObservedObject var updaterState: UpdaterState

    init(updaterState: UpdaterState) {
        self.updaterState = updaterState
    }

    private var isSearching: Bool { searchEngine.isSearching }
    private var motion: Animation? {
        showAnimations && !reduceMotion ? .timingCurve(0.22, 0.72, 0.24, 1, duration: 0.26) : nil
    }
    private var pageID: String { isSearching ? "search" : (showsOverview ? "overview" : selectedTab.rawValue) }
    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .padding(12)
            detail
                .id(pageID)
                .transition(reduceMotion || !showAnimations ? .identity : .asymmetric(
                    insertion: .opacity.combined(with: .offset(x: 0, y: 7)), removal: .opacity))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(motion, value: pageID)
        .background(OrbitDockBackdrop().ignoresSafeArea())
        .tint(OrbitDockOptics.accent(scheme))
        .frame(minWidth: 900, idealWidth: 980, minHeight: 560, idealHeight: 710)
        .background {
            Button("Find") { isSearchFieldFocused = true }
                .keyboardShortcut("f", modifiers: .command)
                .hidden()
        }
    }

    private func navigate(_ tab: SettingsTab) {
        scrollTarget = nil
        searchEngine.query = ""
        showsOverview = false
        selectedTab = tab
    }

    private func navigateOverview() {
        scrollTarget = nil
        searchEngine.query = ""
        showsOverview = true
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 11) {
                Image("OrbitDockSymbol")
                    .renderingMode(.template)
                    .resizable().scaledToFit()
                    .foregroundStyle(LinearGradient(colors: [
                        Color(red: 168.0/255, green: 209.0/255, blue: 1),
                        Color(red: 61.0/255, green: 99.0/255, blue: 166.0/255)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .padding(7)
                    .frame(width: 42, height: 42)
                    .background(OrbitDockSurface(radius: 12, selected: true))
                VStack(alignment: .leading, spacing: 2) {
                    Text("ORBIT").font(.system(size: 10, weight: .semibold)).tracking(2.4)
                    Text("Dock").font(.system(size: 23, weight: .semibold))
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 4)
            .padding(.bottom, 13)

            searchField

            SettingsSidebar(selectedTab: $selectedTab, isSearching: isSearching,
                            showsOverview: showsOverview, selectOverview: navigateOverview, select: navigate)

            VStack(alignment: .leading, spacing: 6) {
                Label(dockPreviews ? "Prévias habilitadas" : "Prévias desativadas",
                      systemImage: dockPreviews ? "checkmark.circle" : "circle.dashed")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Text("Orbit Midnight").font(.caption).foregroundStyle(.secondary)
                Text("v\(version)").font(.caption2.monospacedDigit()).foregroundStyle(.tertiary)
            }
            .padding(10)
        }
        .padding(14)
        .frame(width: 210)
        .frame(maxHeight: .infinity)
        .background(OrbitDockSurface(radius: 22, elevated: true))
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.subheadline).foregroundStyle(.secondary)
            TextField(String(localized: "Search settings…", comment: "Settings search placeholder"),
                      text: $searchEngine.query)
                .textFieldStyle(.plain)
                .font(.callout)
                .focused($isSearchFieldFocused)
            if !searchEngine.query.isEmpty {
                Button {
                    searchEngine.query = ""
                    isSearchFieldFocused = false
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.callout).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Limpar busca")
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 8)
        .background(OrbitDockSurface(radius: 12))
    }

    @ViewBuilder
    private var detail: some View {
        if isSearching {
            VStack(alignment: .leading, spacing: 14) {
                OrbitDockPageHeading(title: "Buscar ajustes", detail: "Encontre uma preferência ou ferramenta.")
                SettingsSearchResultsView(engine: searchEngine) { item in
                    navigate(SettingsTab(rawValue: item.tab) ?? .general)
                    scrollTarget = item.id
                }
            }
            .padding(.horizontal, 26).padding(.top, 24).padding(.bottom, 20)
            .frame(maxWidth: 860)
            .frame(maxWidth: .infinity, alignment: .top)
        } else if showsOverview {
            overview
        } else {
            pane(for: selectedTab)
                .environment(\.orbitDockSettingsTab, selectedTab)
                .environment(\.settingsScrollTarget, scrollTarget)
                .onChange(of: scrollTarget) { newTarget in
                    if let newTarget {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            if scrollTarget == newTarget { scrollTarget = nil }
                        }
                    }
                }
        }
    }

    private var overview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                OrbitDockPageHeading(title: "Visão geral", detail: "Suas janelas, sempre ao alcance.")
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Orbit Dock").font(.system(size: 26, weight: .semibold))
                            Label(dockPreviews ? "Prévias habilitadas" : "Prévias desativadas",
                                  systemImage: dockPreviews ? "checkmark.circle" : "circle.dashed")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Button { navigate(.dockPreviews) } label: {
                            Label("Configurar", systemImage: "slider.horizontal.3")
                        }
                        .buttonStyle(OrbitDockActionStyle())
                    }

                    HStack(spacing: 22) {
                        OrbitDockWindowIllustration()
                            .frame(width: 206, height: 132)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 12) {
                            featureState("Miniaturas do Dock", symbol: "dock.rectangle", enabled: dockPreviews)
                            featureState("Alternador de janelas", symbol: "uiwindow.split.2x1", enabled: windowSwitcher)
                            featureState("Cmd+Tab", symbol: "command", enabled: cmdTab)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    HStack {
                        Label("Organização de janelas", systemImage: "rectangle.stack")
                            .font(.caption.weight(.medium))
                        Spacer(minLength: 0)
                        Button("Aparência") { navigate(.appearance) }
                            .buttonStyle(OrbitDockSettingsButtonStyle())
                    }
                }
                .padding(22)
                .background(OrbitDockSurface(radius: 25, elevated: true))

                Text("Ferramentas").font(.title3.weight(.semibold))
                HStack(alignment: .top, spacing: 10) {
                    toolCard(.dockPreviews, detail: "Acesse as janelas pelo Dock.", enabled: dockPreviews)
                    toolCard(.windowSwitcher, detail: "Alterne entre suas janelas.", enabled: windowSwitcher)
                    toolCard(.cmdTab, detail: "Personalize o alternador do Mac.", enabled: cmdTab)
                }
                HStack(alignment: .top, spacing: 12) {
                    quickLink(.gestures, detail: "Toques e movimentos")
                    quickLink(.keybinds, detail: "Ações de teclado")
                }
                HStack(alignment: .top, spacing: 12) {
                    quickLink(.widgets, detail: "Mídia, calendário e pastas")
                    quickLink(.general, detail: "Preferências do aplicativo")
                }
            }
            .padding(.horizontal, 26).padding(.top, 24).padding(.bottom, 28)
            .frame(maxWidth: 860)
            .frame(maxWidth: .infinity, alignment: .top)
        }
    }

    private func featureState(_ title: String, symbol: String, enabled: Bool) -> some View {
        HStack(spacing: 10) {
            OrbitDockModuleIcon(symbol: symbol, size: 33)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.callout.weight(.medium))
                Text(enabled ? "Habilitado" : "Desativado").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Circle().fill(enabled ? Color(red: 0.35, green: 0.79, blue: 0.70) : Color.secondary.opacity(0.5))
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
        }
    }

    private func toolCard(_ tab: SettingsTab, detail: String, enabled: Bool) -> some View {
        Button { navigate(tab) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    OrbitDockModuleIcon(symbol: tab.systemImage, size: 38)
                    Spacer(minLength: 0)
                    Image(systemName: enabled ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(enabled ? OrbitDockOptics.accent(scheme) : Color.secondary)
                }
                Text(verbatim: tab.localizedTitle).font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .padding(13)
            .background(OrbitDockSurface(radius: 15, selected: enabled))
        }
        .buttonStyle(OrbitDockCardStyle(radius: 15))
    }

    private func quickLink(_ tab: SettingsTab, detail: String) -> some View {
        Button { navigate(tab) } label: {
            HStack(spacing: 12) {
                OrbitDockModuleIcon(symbol: tab.systemImage, size: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: tab.localizedTitle).font(.headline)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(13).frame(maxWidth: .infinity, alignment: .leading)
            .background(OrbitDockSurface(radius: 16))
        }
        .buttonStyle(OrbitDockCardStyle(radius: 16))
    }

    @ViewBuilder
    private func pane(for tab: SettingsTab) -> some View {
        switch tab {
        case .general: MainSettingsView()
        case .dockPreviews: DockPreviewsSettingsView()
        case .windowSwitcher: WindowSwitcherBehaviorSettingsView()
        case .gestures: GesturesSettingsView()
        case .keybinds: KeybindsSettingsView()
        case .cmdTab: CmdTabSettingsView()
        case .appearance: AppearanceSettingsView()
        case .filters: FiltersSettingsView()
        case .widgets: WidgetSettingsView()
        case .advanced: AdvancedSettingsView()
        case .support: SupportSettingsView(updaterState: updaterState)
        }
    }
}

// Settings-only artwork. It is a static schematic, not an actual window capture.
private struct OrbitDockWindowIllustration: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            Ellipse().fill(RadialGradient(colors: [OrbitDockOptics.accent(scheme).opacity(0.24), .clear],
                                           center: .center, startRadius: 8, endRadius: 112))
            Ellipse().strokeBorder(OrbitDockOptics.accent(scheme).opacity(0.24), lineWidth: 1)
                .frame(width: 194, height: 83).rotationEffect(.degrees(-16))
            Ellipse().strokeBorder(OrbitDockOptics.accent(scheme).opacity(0.13), lineWidth: 1)
                .frame(width: 187, height: 77).rotationEffect(.degrees(18))
            windowFace(width: 132, height: 82, front: false)
                .rotationEffect(.degrees(-8)).offset(x: -23, y: -11)
            windowFace(width: 144, height: 88, front: true)
                .offset(x: 19, y: 6)
        }
    }

    private func windowFace(width: CGFloat, height: CGFloat, front: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 15)
                .fill(LinearGradient(colors: [
                    Color(red: 0.92, green: 0.96, blue: 1), Color(red: 0.48, green: 0.60, blue: 0.76),
                    Color(red: 0.18, green: 0.25, blue: 0.38), Color(red: 0.60, green: 0.73, blue: 0.88),
                    Color(red: 0.27, green: 0.35, blue: 0.49)
                ], startPoint: .topLeading, endPoint: .bottomTrailing))
            OrbitDockSurface(radius: 12, selected: front).padding(3)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 4) {
                    Circle().fill(Color(red: 0.87, green: 0.43, blue: 0.43)).frame(width: 5, height: 5)
                    Circle().fill(Color(red: 0.85, green: 0.67, blue: 0.35)).frame(width: 5, height: 5)
                    Circle().fill(Color(red: 0.40, green: 0.72, blue: 0.57)).frame(width: 5, height: 5)
                    Spacer(minLength: 0)
                }
                Rectangle().fill(OrbitDockOptics.accent(scheme).opacity(0.22)).frame(height: 1)
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 4).fill(OrbitDockOptics.accent(scheme).opacity(0.13)).frame(width: 26)
                    VStack(alignment: .leading, spacing: 6) {
                        RoundedRectangle(cornerRadius: 4).fill(OrbitDockOptics.accent(scheme).opacity(0.19))
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 4).fill(OrbitDockOptics.accent(scheme).opacity(0.10))
                            RoundedRectangle(cornerRadius: 4).fill(OrbitDockOptics.accent(scheme).opacity(0.16))
                        }
                    }
                }
            }.padding(11)
        }
        .frame(width: width, height: height)
        .shadow(color: .black.opacity(scheme == .dark ? 0.22 : 0.09), radius: 5, x: 0, y: 3)
    }
}

struct OrbitDockPageHeading: View {
    let title: String
    let detail: String
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: title).font(.system(size: 30, weight: .semibold))
            Text(verbatim: detail).font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct OrbitDockModuleIntro: View {
    let tab: SettingsTab
    private var purpose: (String, String) {
        switch tab {
        case .general: ("Seu espaço de trabalho", "Inicialização, comportamento e preferências gerais.")
        case .dockPreviews: ("Veja antes de abrir", "Ajuste como as janelas aparecem ao passar pelo Dock.")
        case .windowSwitcher: ("Mude de janela com fluidez", "Defina a navegação, a seleção e a organização do alternador.")
        case .cmdTab: ("Mais controle com Cmd+Tab", "Personalize a experiência de alternar entre aplicativos.")
        case .gestures: ("O movimento vira ação", "Configure os gestos que usa para navegar e organizar janelas.")
        case .keybinds: ("Tudo ao alcance do teclado", "Escolha os atalhos de cada ação.")
        case .appearance: ("Seu Dock, do seu jeito", "Ajuste as visualizações sem alterar o painel Midnight.")
        case .filters: ("Mantenha somente o essencial", "Escolha quais aplicativos e janelas aparecem.")
        case .widgets: ("Informações no momento certo", "Controles de mídia, calendário e navegação de pastas.")
        case .advanced: ("Ajuste fino", "Gerencie desempenho, captura e integração com o macOS.")
        case .support: ("Permissões e atualizações", "Confira os acessos necessários e mantenha o aplicativo atualizado.")
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            OrbitDockPageHeading(title: tab.localizedTitle, detail: tab.localizedSubtitle)
            HStack(spacing: 18) {
                OrbitDockModuleIcon(symbol: tab.systemImage, size: 68)
                VStack(alignment: .leading, spacing: 7) {
                    Text(purpose.0).font(.system(size: 23, weight: .semibold))
                    Text(purpose.1).font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(OrbitDockSurface(radius: 24, elevated: true))
        }
    }
}

struct OrbitDockModuleIcon: View {
    @Environment(\.colorScheme) private var scheme
    let symbol: String
    let size: CGFloat
    var body: some View {
        ZStack {
            OrbitDockSurface(radius: size * 0.29, selected: size >= 34)
            if size >= 44 {
                RoundedRectangle(cornerRadius: size * 0.24)
                    .fill(LinearGradient(colors: [.white.opacity(0.12), .clear, .black.opacity(0.10)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .padding(2)
            }
            Image(systemName: symbol)
                .font(.system(size: size * 0.47, weight: .medium))
                .foregroundStyle(LinearGradient(colors: [OrbitDockOptics.accent(scheme), OrbitDockOptics.accent(scheme).opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(size >= 44 && scheme == .dark ? 0.35 : 0), radius: 1, x: 0, y: 1)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct OrbitDockCardStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    @AnimationsEnabled private var showAnimations
    @State private var hovered = false
    let radius: CGFloat
    var strong = false
    func makeBody(configuration: Configuration) -> some View {
        let active = hovered && enabled
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        configuration.label
            .overlay { shape.fill(LinearGradient(colors: [.white.opacity(active ? (strong ? 0.17 : 0.09) : 0), OrbitDockOptics.accent(scheme).opacity(active ? 0.035 : 0)], startPoint: .topLeading, endPoint: .bottomTrailing)).allowsHitTesting(false) }
            .overlay { shape.strokeBorder(OrbitDockOptics.accent(scheme).opacity(active ? (strong ? 0.75 : 0.46) : 0), lineWidth: 1).allowsHitTesting(false) }
            .scaleEffect(configuration.isPressed && !reduceMotion && showAnimations ? 0.985 : 1)
            .opacity(configuration.isPressed && enabled ? 0.86 : (enabled ? 1 : 0.5))
            .contentShape(shape)
            .onHover { hovered = $0 }
            .animation(reduceMotion || !showAnimations ? nil : .easeOut(duration: 0.16), value: active)
            .animation(reduceMotion || !showAnimations ? nil : .easeOut(duration: 0.10), value: configuration.isPressed)
    }
}

struct OrbitDockActionStyle: PrimitiveButtonStyle {
    @Environment(\.colorScheme) private var scheme
    func makeBody(configuration: Configuration) -> some View {
        Button(configuration)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(scheme == .dark ? Color(red: 0.045, green: 0.08, blue: 0.14) : .white)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Capsule().fill(LinearGradient(colors: [OrbitDockOptics.accent(scheme), OrbitDockOptics.accent(scheme).opacity(0.77)], startPoint: .top, endPoint: .bottom)))
            .buttonStyle(OrbitDockCardStyle(radius: 30, strong: true))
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
            if elevated && !reduceTransparency {
                shape.fill(.regularMaterial)
            } else {
                shape.fill(OrbitDockOptics.panel(scheme))
            }
            if !reduceTransparency {
                shape.fill(LinearGradient(colors: [OrbitDockOptics.accent(scheme).opacity(selected ? 0.21 : (elevated ? 0.10 : 0.035)), OrbitDockOptics.canvas(scheme).opacity(elevated ? 0.58 : 0.13)], startPoint: .topLeading, endPoint: .bottomTrailing))
                if elevated || selected {
                    shape.fill(RadialGradient(colors: [.white.opacity(scheme == .dark ? 0.095 : 0.32), .clear], center: .topLeading, startRadius: 0, endRadius: 220))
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
