import Cocoa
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
            window.toolbarStyle = .unified

            let toolbar = NSToolbar(identifier: "SettingsToolbar")
            toolbar.delegate = self
            toolbar.showsBaselineSeparator = false
            toolbar.allowsUserCustomization = false
            toolbar.autosavesConfiguration = false
            window.toolbar = toolbar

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

extension SettingsManager: NSToolbarDelegate {
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        []
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        []
    }
}

extension SettingsManager: NSWindowDelegate {
    func windowDidBecomeKey(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

        guard let window = notification.object as? NSWindow else {
            return
        }

        func findSplitView(in view: NSView) -> NSSplitView? {
            if let splitView = view as? NSSplitView {
                return splitView
            }
            for subview in view.subviews {
                if let found = findSplitView(in: subview) {
                    return found
                }
            }
            return nil
        }

        DispatchQueue.main.async {
            if let contentView = window.contentView,
               let splitView = findSplitView(in: contentView),
               let splitViewController = splitView.delegate as? NSSplitViewController
            {
                splitViewController.splitViewItems.first?.isCollapsed = false
                splitViewController.splitViewItems.first?.canCollapse = false
                splitViewController.splitViewItems.first?.holdingPriority = .defaultHigh
                splitViewController.splitViewItems.first?.minimumThickness = 230
                splitViewController.splitViewItems.first?.maximumThickness = 230
            }
        }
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
    @State private var selectedTab = SettingsTab.general
    @StateObject private var searchEngine = SettingsSearchEngine()
    @State private var scrollTarget: String?
    @FocusState private var isSearchFieldFocused: Bool
    @ObservedObject var updaterState: UpdaterState

    init(updaterState: UpdaterState) {
        self.updaterState = updaterState
    }

    private var isSearching: Bool {
        searchEngine.isSearching
    }

    private var toolbarTitle: String {
        isSearching
            ? String(localized: "Search", comment: "Toolbar title while searching settings")
            : selectedTab.localizedTitle
    }

    private var toolbarSubtitle: String {
        isSearching ? "" : selectedTab.localizedSubtitle
    }

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all), sidebar: {
            sidebar
        }, detail: {
            detail
        })
        .background {
            Button("Find") {
                isSearchFieldFocused = true
            }
            .keyboardShortcut("f", modifiers: .command)
            .hidden()
        }
    }

    private var sidebar: some View {
        SettingsSidebar(selectedTab: $selectedTab, isSearching: isSearching) { tab in
            searchEngine.query = ""
            selectedTab = tab
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image("OrbitDockSymbol")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 27, height: 27)
                        .foregroundStyle(LinearGradient(colors: [
                            Color(red: 168.0/255, green: 209.0/255, blue: 1),
                            Color(red: 61.0/255, green: 99.0/255, blue: 166.0/255)
                        ], startPoint: .topLeading, endPoint: .bottomTrailing))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Orbit Dock").font(.headline)
                        Text("MIDNIGHT").font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .tracking(2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                searchField
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 6) {
                Image("OrbitDockSymbol")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 13, height: 13)
                    .foregroundStyle(OrbitDockOptics.accent(scheme))
                Text("Orbit Midnight")
                    .font(.caption.weight(.medium))
                Spacer(minLength: 0)
                Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                    .font(.caption2.monospacedDigit())
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(OrbitDockSurface(radius: 12))
            .padding(.horizontal, 9)
        }
        .padding(.vertical, 10)
        .background(OrbitDockSurface(radius: 22, elevated: true))
        .padding(8)
        .frame(minWidth: 230, maxWidth: 230)
        .modifier(HideSidebarToggleModifier())
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            TextField(
                String(localized: "Search settings…", comment: "Settings search placeholder"),
                text: $searchEngine.query
            )
            .textFieldStyle(.plain)
            .font(.callout)
            .focused($isSearchFieldFocused)

            if !searchEngine.query.isEmpty {
                Button {
                    searchEngine.query = ""
                    isSearchFieldFocused = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(OrbitDockSurface(radius: 16))
        .padding(.horizontal, 10)
        .padding(.top, 2)
        .padding(.bottom, 8)
    }

    private var detail: some View {
        VStack(spacing: 0) {
            if !isSearching {
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(verbatim: selectedTab.localizedTitle)
                            .font(.system(size: 26, weight: .semibold))
                            .lineLimit(2)
                        Text(verbatim: selectedTab.localizedSubtitle)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    OrbitDockModuleArtwork(symbol: selectedTab.systemImage)
                        .id(selectedTab)
                        .transition(.opacity)
                        .animation(showAnimations && !reduceMotion ? .timingCurve(0.22, 0.72, 0.24, 1, duration: 0.26) : nil, value: selectedTab)
                }
                .padding(20)
                .background(OrbitDockSurface(radius: 25, elevated: true))
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 4)
            }
            if isSearching {
                SettingsSearchResultsView(engine: searchEngine) { item in
                    selectedTab = SettingsTab(rawValue: item.tab) ?? .general
                    searchEngine.query = ""
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        scrollTarget = item.id
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                pane(for: selectedTab)
                    .environment(\.settingsScrollTarget, scrollTarget)
                    .onChange(of: scrollTarget) { newTarget in
                        if newTarget != nil {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                scrollTarget = nil
                            }
                        }
                    }
            }
        }
        .background(OrbitDockBackdrop())
        .tint(OrbitDockOptics.accent(scheme))
        .navigationTitle(Text(verbatim: isSearching ? toolbarTitle : "Orbit Dock"))
        .navigationSubtitle(Text(verbatim: isSearching ? "" : "Midnight"))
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

private struct HideSidebarToggleModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 14.0, *) {
            content.toolbar(removing: .sidebarToggle)
        } else {
            content
        }
    }
}


private struct OrbitDockModuleArtwork: View {
    @Environment(\.colorScheme) private var scheme
    let symbol: String
    var body: some View {
        ZStack {
            Ellipse()
                .fill(RadialGradient(colors: [OrbitDockOptics.accent(scheme).opacity(0.24), .clear], center: .center, startRadius: 0, endRadius: 66))
                .frame(width: 132, height: 80)
            OrbitDockSurface(radius: 15)
                .frame(width: 86, height: 53)
                .rotationEffect(.degrees(-9))
                .offset(x: -14, y: 8)
            RoundedRectangle(cornerRadius: 16)
                .fill(LinearGradient(stops: [
                    .init(color: Color(red: 0.92, green: 0.96, blue: 1), location: 0),
                    .init(color: Color(red: 0.48, green: 0.60, blue: 0.76), location: 0.27),
                    .init(color: Color(red: 0.18, green: 0.25, blue: 0.38), location: 0.55),
                    .init(color: Color(red: 0.60, green: 0.73, blue: 0.88), location: 0.82),
                    .init(color: Color(red: 0.27, green: 0.35, blue: 0.49), location: 1)
                ], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 90, height: 59)
            OrbitDockSurface(radius: 13, selected: true)
                .frame(width: 84, height: 53)
            VStack(spacing: 0) {
                HStack(spacing: 3) {
                    Circle().fill(OrbitDockOptics.accent(scheme).opacity(0.75))
                    Circle().fill(OrbitDockOptics.accent(scheme).opacity(0.45))
                    Circle().fill(OrbitDockOptics.accent(scheme).opacity(0.25))
                    Spacer(minLength: 0)
                }
                .frame(height: 4)
                .padding(.horizontal, 7)
                .padding(.top, 5)
                Spacer(minLength: 0)
                Image(systemName: symbol)
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(OrbitDockOptics.accent(scheme))
                    .shadow(color: .black.opacity(scheme == .dark ? 0.3 : 0), radius: 1, x: 0, y: 1)
                Spacer(minLength: 0)
            }
            .frame(width: 84, height: 53)
        }
        .frame(width: 115, height: 76)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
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
