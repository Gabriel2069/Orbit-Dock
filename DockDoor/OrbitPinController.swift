import AppKit
import ApplicationServices
import Carbon
import Defaults
import ScreenCaptureKit
import SwiftUI
import VideoToolbox

// A pin is a local, read-only mirror, never a mutation of another app's
// window level. Keep its stream separate from hover-preview lifetimes.
@MainActor
final class OrbitPinController: NSObject, ObservableObject, NSMenuDelegate {
    static let shared = OrbitPinController()

    struct Key: Hashable {
        let windowID: CGWindowID
        let pid: pid_t
    }
    struct Entry: Identifiable {
        let id: Key
        let title: String
        let appName: String
    }

    @Published private(set) var entries: [Entry] = []
    @Published private(set) var shortcutAvailable = false
    @Published private(set) var message = ""
    private var sessions: [Key: OrbitPinSession] = [:]
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var watchdog: Timer?
    private var active = true
    private let maximumPins = 4
    let menu = NSMenu(title: "Orbit Pin")

    private override init() {
        super.init()
        menu.delegate = self
    }

    func configureShortcut() {
        let enabled = Defaults[.orbitPinShortcutEnabled]
        if !enabled {
            unregisterShortcut()
            return
        }
        guard hotKey == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        if handler == nil {
            let installed = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                guard let event else { return OSStatus(eventNotHandledErr) }
                var identifier = EventHotKeyID()
                let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
                guard result == noErr, identifier.signature == 0x4F50494E, identifier.id == 1 else {
                    return OSStatus(eventNotHandledErr)
                }
                Task { @MainActor in OrbitPinController.shared.toggleFocused() }
                return noErr
            }, 1, &eventType, nil, &handler)
            guard installed == noErr else {
                message = "Não foi possível registrar o atalho. Use o menu Orbit Pin."
                shortcutAvailable = false
                return
            }
        }
        let identifier = EventHotKeyID(signature: 0x4F50494E, id: 1)
        let registered = RegisterEventHotKey(UInt32(kVK_ANSI_P), UInt32(controlKey | optionKey | cmdKey),
            identifier, GetApplicationEventTarget(), 0, &hotKey)
        shortcutAvailable = registered == noErr && hotKey != nil
        if !shortcutAvailable { message = "Atalho ocupado. Use o menu ou as miniaturas." }
    }

    private func unregisterShortcut() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        if let handler { RemoveEventHandler(handler) }
        handler = nil
        shortcutAvailable = false
    }

    func toggleFocused() {
        // Never guess from a stale preview when the exact focused window is absent.
        guard AXIsProcessTrusted(),
              let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let focused = try? AXUIElementCreateApplication(app.processIdentifier).focusedWindow(),
              let id = try? focused.cgWindowId(),
              let window = WindowUtil.windowInfo(for: focused, app: app, windowID: id) else {
            report("Selecione uma janela de outro aplicativo e autorize Acessibilidade.")
            return
        }
        toggle(window)
    }

    func isPinned(_ window: WindowInfo) -> Bool {
        sessions[key(for: window)] != nil
    }

    private func key(for window: WindowInfo) -> Key {
        Key(windowID: window.id, pid: window.ownerApp.processIdentifier)
    }

    func toggle(_ window: WindowInfo) {
        let key = key(for: window)
        if sessions[key] != nil { unpin(key); return }
        guard active, !window.isWindowlessApp, !window.isMinimized, !window.isHidden,
              key.windowID != 0, key.pid != ProcessInfo.processInfo.processIdentifier,
              !window.ownerApp.isTerminated, !WindowUtil.isAppFiltered(window.app),
              !WindowUtil.isAppFiltered(window.ownerApp) else {
            report("Esta janela não está disponível para fixação.")
            return
        }
        guard WindowUtil.shouldCaptureWindowImages(), CGPreflightScreenCaptureAccess() else {
            report("Permita Gravação de Tela e habilite as prévias de imagem nos ajustes do Dock.")
            return
        }
        guard sessions.count < maximumPins else {
            report("Limite de quatro janelas fixadas. Desafixe uma antes de continuar.")
            return
        }

        let name = window.app.localizedName ?? "Aplicativo"
        let title = window.windowName.flatMap { $0.isEmpty ? nil : $0 } ?? name
        let entry = Entry(id: key, title: title, appName: name)
        let session = OrbitPinSession(entry: entry, source: window) { [weak self] key, reason in
            guard let self else { return }
            self.unpin(key)
            if let reason { self.message = reason }
        }
        sessions[key] = session
        entries.append(entry)
        message = ""
        session.open(index: entries.count - 1)
        startWatchdog()
    }

    func unpin(_ key: Key) {
        guard let session = sessions.removeValue(forKey: key) else { return }
        entries.removeAll { $0.id == key }
        session.close()
        if sessions.isEmpty {
            watchdog?.invalidate()
            watchdog = nil
        }
    }

    func unpinAll() {
        for key in Array(sessions.keys) { unpin(key) }
    }

    func suspend() {
        active = false
        unpinAll()
    }

    func resume() { active = true }

    func shutdown() {
        suspend()
        unregisterShortcut()
    }

    func enforcePrivacy() {
        guard !sessions.isEmpty else { return }
        if !WindowUtil.shouldCaptureWindowImages() || !CGPreflightScreenCaptureAccess() {
            unpinAll()
            message = "Captura desativada. Janelas fixadas encerradas."
            return
        }
        for session in Array(sessions.values) {
            if WindowUtil.isAppFiltered(session.source.app) || WindowUtil.isAppFiltered(session.source.ownerApp) {
                unpin(session.entry.id)
            }
        }
    }

    private func startWatchdog() {
        guard watchdog == nil else { return }
        watchdog = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { _ in
            Task { @MainActor in OrbitPinController.shared.validateSources() }
        }
    }

    private func validateSources() {
        enforcePrivacy()
        for session in Array(sessions.values) where !session.sourceStillValid() {
            unpin(session.entry.id)
            message = "A janela original não está mais disponível."
        }
    }

    private func report(_ text: String) {
        message = text
        NSSound.beep()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let focused = NSMenuItem(title: "Fixar/desafixar janela ativa (⌃⌥⌘P)", action: #selector(focusedAction), keyEquivalent: "")
        focused.target = self
        focused.image = NSImage(systemSymbolName: "pin", accessibilityDescription: nil)
        menu.addItem(focused)
        menu.addItem(.separator())
        if entries.isEmpty {
            let item = NSMenuItem(title: "Nenhuma janela fixada", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        for entry in entries {
            let item = NSMenuItem(title: "Desafixar \(entry.title)", action: #selector(unpinAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = entry.id
            item.image = NSImage(systemSymbolName: "pin.slash", accessibilityDescription: nil)
            menu.addItem(item)
        }
        if !entries.isEmpty {
            menu.addItem(.separator())
            let item = NSMenuItem(title: "Desafixar todas", action: #selector(clearAction), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        if !message.isEmpty {
            let item = NSMenuItem(title: message, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
    }

    @objc private func focusedAction() { toggleFocused() }
    @objc private func clearAction() { unpinAll() }
    @objc private func unpinAction(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? Key else { return }
        unpin(key)
    }
}

@MainActor
private final class OrbitPinSession: NSObject, ObservableObject, NSWindowDelegate {
    let entry: OrbitPinController.Entry
    let source: WindowInfo
    @Published private(set) var image: CGImage?
    @Published var opacity = 1.0
    @Published private(set) var state = "Conectando…"
    private let onClose: (OrbitPinController.Key, String?) -> Void
    private var panel: NSPanel?
    private var stream: SCStream?
    private var output: OrbitPinStreamOutput?
    private var task: Task<Void, Never>?
    private var closed = false
    private let created = Date()

    init(entry: OrbitPinController.Entry, source: WindowInfo,
         onClose: @escaping (OrbitPinController.Key, String?) -> Void) {
        self.entry = entry
        self.source = source
        self.onClose = onClose
        super.init()
    }

    func open(index: Int) {
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1000, height: 700)
        let width = min(440, max(220, visible.width * 0.36))
        let ratio = source.frame.width > 0 && source.frame.height > 0 ? source.frame.height / source.frame.width : 0.62
        let height = min(visible.height * 0.70, max(160, width * ratio + 68))
        let offset = CGFloat(index) * 24
        let frame = CGRect(x: max(visible.minX + 12, visible.maxX - width - 20 - offset),
                           y: max(visible.minY + 12, visible.maxY - height - 22 - offset),
                           width: width, height: height)
        let panel = NSPanel(contentRect: frame, styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.title = "Orbit Pin · \(entry.appName)"
        panel.titlebarAppearsTransparent = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.backgroundColor = NSColor(srgbRed: 12/255, green: 16/255, blue: 27/255, alpha: 1)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.minSize = NSSize(width: 220, height: 150)
        panel.maxSize = NSSize(width: 1600, height: 1200)
        panel.sharingType = .none
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: OrbitPinContent(session: self))
        self.panel = panel
        panel.orderFrontRegardless()
        task = Task { [weak self] in await self?.startCapture() }
    }

    private func startCapture() async {
        guard !closed, WindowUtil.shouldCaptureWindowImages(),
              let content = await WindowUtil.getShareableContent(onScreenWindowsOnly: false),
              !closed, !Task.isCancelled,
              let window = content.windows.first(where: {
                  $0.windowID == entry.id.windowID && $0.owningApplication?.processID == entry.id.pid
              }), window.frame.width > 0, window.frame.height > 0 else {
            if !closed { fail("A janela não pôde ser capturada.") }
            return
        }
        let config = SCStreamConfiguration()
        let scale = min(2, 1280 / max(window.frame.width, window.frame.height))
        config.width = max(1, Int(window.frame.width * scale))
        config.height = max(1, Int(window.frame.height * scale))
        config.minimumFrameInterval = CMTime(value: 1, timescale: 15)
        config.queueDepth = 3
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        config.capturesAudio = false
        config.scalesToFit = true
        let sink = OrbitPinStreamOutput(onFrame: { [weak self] frame in
            Task { @MainActor in
                guard let self, !self.closed else { return }
                self.image = frame
                self.state = "Ao vivo"
            }
        }, onStop: { [weak self] in
            Task { @MainActor in self?.fail("A captura da janela foi interrompida.") }
        })
        let candidate = SCStream(filter: SCContentFilter(desktopIndependentWindow: window), configuration: config, delegate: sink)
        do {
            try candidate.addStreamOutput(sink, type: .screen, sampleHandlerQueue: sink.queue)
            try await candidate.startCapture()
            guard !closed, !Task.isCancelled, WindowUtil.shouldCaptureWindowImages() else {
                try? await candidate.stopCapture()
                return
            }
            stream = candidate
            output = sink
        } catch {
            try? await candidate.stopCapture()
            if !closed { fail("Não foi possível iniciar a captura: \(error.localizedDescription)") }
        }
    }

    func sourceStillValid() -> Bool {
        guard !closed, !source.ownerApp.isTerminated, !source.ownerApp.isHidden,
              WindowUtil.shouldCaptureWindowImages() else { return false }
        guard !((try? source.axElement.isMinimized()) ?? false) else { return false }
        guard let descriptions = CGWindowListCopyWindowInfo(.optionIncludingWindow, entry.id.windowID) as? [[String: Any]],
              descriptions.contains(where: {
                  ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == entry.id.windowID &&
                  ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == entry.id.pid
              }) else { return false }
        return image != nil || Date().timeIntervalSince(created) < 20
    }

    func revealSource() {
        guard sourceStillValid() else { fail("A janela original foi encerrada."); return }
        source.bringToFront()
    }

    func setOpacity(_ value: Double) {
        opacity = min(1, max(0.35, value))
        panel?.alphaValue = CGFloat(opacity)
    }

    func windowWillClose(_ notification: Notification) {
        onClose(entry.id, nil)
    }

    private func fail(_ reason: String) {
        guard !closed else { return }
        onClose(entry.id, reason)
    }

    func close() {
        guard !closed else { return }
        closed = true
        task?.cancel()
        task = nil
        image = nil
        let old = stream
        let retainedOutput = output
        stream = nil
        output = nil
        panel?.delegate = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel?.close()
        panel = nil
        if let old {
            Task { _ = retainedOutput; try? await old.stopCapture() }
        }
    }
}

private final class OrbitPinStreamOutput: NSObject, SCStreamOutput, SCStreamDelegate {
    let queue = DispatchQueue(label: "com.gabriel2069.orbitdock.pin.stream", qos: .userInitiated)
    private let onFrame: (CGImage) -> Void
    private let onStop: () -> Void

    init(onFrame: @escaping (CGImage) -> Void, onStop: @escaping () -> Void) {
        self.onFrame = onFrame
        self.onStop = onStop
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) { onStop() }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let status = attachments.first?[.status] as? Int,
              status == SCFrameStatus.complete.rawValue,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        var image: CGImage?
        VTCreateCGImageFromCVPixelBuffer(pixelBuffer, options: nil, imageOut: &image)
        if let image { onFrame(image) }
    }
}

private struct OrbitPinContent: View {
    @ObservedObject var session: OrbitPinSession
    private let glacier = Color(red: 167/255, green: 201/255, blue: 246/255)
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Color(red: 12/255, green: 16/255, blue: 27/255)
                if let image = session.image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                } else {
                    VStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(session.state).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 9) {
                Image(systemName: "pin.fill").foregroundStyle(glacier)
                Text(session.entry.title).lineLimit(1).font(.caption.weight(.medium))
                Spacer(minLength: 4)
                Image(systemName: "circle.lefthalf.filled").foregroundStyle(.secondary)
                Slider(value: Binding(get: { session.opacity }, set: { session.setOpacity($0) }), in: 0.35...1)
                    .frame(width: 58).accessibilityLabel("Opacidade")
                Button { session.revealSource() } label: { Image(systemName: "arrow.up.right.square") }
                    .buttonStyle(.borderless).help("Abrir janela original").accessibilityLabel("Abrir janela original")
                Button { OrbitPinController.shared.unpin(session.entry.id) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless).help("Desafixar").accessibilityLabel("Desafixar")
            }
            .padding(10)
            .background(Color(red: 23/255, green: 33/255, blue: 49/255))
        }
        .preferredColorScheme(.dark)
    }
}

struct OrbitPinSettingsView: View {
    @Default(.orbitPinShortcutEnabled) private var shortcutEnabled
    @ObservedObject private var pins = OrbitPinController.shared

    var body: some View {
        SettingsSection("Orbit Pin", symbol: "pin") {
            Toggle(isOn: $shortcutEnabled) {
                Text("Atalho global de janela fixada")
            }
            .settingsSearchTarget("general.orbitPinShortcut")
            .settingsAnnotation("⌃⌥⌘P fixa ou desafixa a janela ativa. Também disponível no menu da miniatura.")
            .onChange(of: shortcutEnabled) { _ in pins.configureShortcut() }

            Text("Espelhamento ao vivo, somente visual. Clique no botão de abrir para interagir com a janela original. Até quatro janelas; a captura termina ao desafixar, bloquear ou suspender o Mac.")
                .font(.caption).foregroundStyle(.secondary)
            if shortcutEnabled && !pins.shortcutAvailable {
                Text("Atalho indisponível. Use o menu Orbit Pin.").font(.caption).foregroundStyle(.orange)
            }
            if pins.entries.isEmpty {
                Text("Nenhuma janela fixada").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(pins.entries) { entry in
                LabeledContent(entry.title) {
                    Button("Desafixar") { pins.unpin(entry.id) }.buttonStyle(.settings)
                }
            }
            if !pins.entries.isEmpty {
                Button("Desafixar todas") { pins.unpinAll() }.buttonStyle(.settings)
            }
            if !pins.message.isEmpty { Text(pins.message).font(.caption).foregroundStyle(.secondary) }
        }
    }
}
