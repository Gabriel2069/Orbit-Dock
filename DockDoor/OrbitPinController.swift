import AppKit
import ApplicationServices
import Carbon
import Defaults
import ScreenCaptureKit
import SwiftUI
import VideoToolbox

// Original-window Pin uses public AX raise actions. Cinema alone uses a capture stream.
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
        let cinema: Bool
        var modeName: String { cinema ? "Cinema" : "Janela original" }
    }

    @Published private(set) var entries: [Entry] = []
    @Published private(set) var shortcutAvailable = false
    @Published private(set) var message = ""
    private var sessions: [Key: OrbitPinSession] = [:]
    private var original: OriginalPinSession?
    private var originalTimer: Timer?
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
                    EventParamType(typeEventHotKeyID), nil, numericCast(MemoryLayout<EventHotKeyID>.size), nil, &identifier)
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

    func toggleFocused(cinema: Bool = false) {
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
        if cinema { pinVideo(window) } else { toggle(window) }
    }

    func isPinned(_ window: WindowInfo) -> Bool {
        original?.entry.id == key(for: window)
    }

    private func key(for window: WindowInfo) -> Key {
        Key(windowID: window.id, pid: window.ownerApp.processIdentifier)
    }

    func toggle(_ window: WindowInfo) {
        let key = key(for: window)
        if original?.entry.id == key { unpin(key); return }
        pinOriginal(window)
    }

    func pinOriginal(_ window: WindowInfo) {
        let key = key(for: window)
        guard active, AXIsProcessTrusted(), !window.isWindowlessApp, !window.isMinimized,
              !window.isHidden, key.windowID != 0, !window.ownerApp.isTerminated,
              key.pid != ProcessInfo.processInfo.processIdentifier,
              !WindowUtil.isAppFiltered(window.app), !WindowUtil.isAppFiltered(window.ownerApp),
              (try? window.axElement.cgWindowId()) == key.windowID else {
            report("Permita Acessibilidade e selecione uma janela original visível.")
            return
        }
        if original?.entry.id == key { return }
        let name = window.app.localizedName ?? "Aplicativo"
        let title = window.windowName.flatMap { $0.isEmpty ? nil : $0 } ?? name
        let entry = Entry(id: key, title: title, appName: name, cinema: false)
        let candidate = OriginalPinSession(entry: entry, source: window)
        guard candidate.raise() == .success else {
            report("O aplicativo não aceitou a ação de elevar a janela original.")
            return
        }

        // One original avoids a z-order fight between multiple overlapping pins.
        if let previous = original { unpin(previous.entry.id) }
        if sessions[key] != nil { unpin(key) }
        original = candidate
        entries.append(entry)
        message = ""
        let timer = Timer(timeInterval: 0.4, repeats: true) { _ in
            Task { @MainActor in OrbitPinController.shared.refreshOriginal() }
        }
        timer.tolerance = 0.08
        originalTimer = timer
        RunLoop.main.add(timer, forMode: .default)
    }

    private func refreshOriginal() {
        guard let original else { return }
        switch original.refresh() {
        case .ok:
            if message == OriginalPinSession.coveredMessage { message = "" }
        case .covered:
            if message != OriginalPinSession.coveredMessage { message = OriginalPinSession.coveredMessage }
        case .gone:
            unpin(original.entry.id)
            message = "A janela original não está mais disponível ou a permissão de Acessibilidade foi retirada."
        }
    }

    func pinVideo(_ window: WindowInfo) {
        if sessions[key(for: window)] != nil { return }
        pinCinema(window)
    }

    private func pinCinema(_ window: WindowInfo) {
        let key = key(for: window)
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
        if original?.entry.id == key { unpin(key) }
        let entry = Entry(id: key, title: title, appName: name, cinema: true)
        let session = OrbitPinSession(entry: entry, source: window, cinema: true) { [weak self] key, reason in
            guard let self else { return }
            self.unpin(key)
            if let reason { self.message = reason }
        }
        sessions[key] = session
        entries.append(entry)
        message = ""
        session.open(index: sessions.count - 1)
        startWatchdog()
    }

    func unpin(_ key: Key) {
        if original?.entry.id == key {
            originalTimer?.invalidate()
            originalTimer = nil
            original = nil
            entries.removeAll { $0.id == key }
            if message == OriginalPinSession.coveredMessage { message = "" }
            return
        }
        guard let session = sessions.removeValue(forKey: key) else { return }
        entries.removeAll { $0.id == key }
        session.close()
        if sessions.isEmpty {
            watchdog?.invalidate()
            watchdog = nil
        }
    }

    func unpinAll() {
        if let original { unpin(original.entry.id) }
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
        if let original, !AXIsProcessTrusted() || WindowUtil.isAppFiltered(original.source.app) || WindowUtil.isAppFiltered(original.source.ownerApp) {
            unpin(original.entry.id)
        }
        guard !sessions.isEmpty else { return }
        if !WindowUtil.shouldCaptureWindowImages() || !CGPreflightScreenCaptureAccess() {
            for key in Array(sessions.keys) { unpin(key) }
            message = "Captura desativada. Sessões Cinema encerradas."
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
        let cinema = NSMenuItem(title: "Fixar vídeo (modo Cinema)", action: #selector(cinemaAction), keyEquivalent: "")
        cinema.target = self
        cinema.image = NSImage(systemSymbolName: "pip", accessibilityDescription: nil)
        menu.addItem(cinema)
        menu.addItem(.separator())
        if entries.isEmpty {
            let item = NSMenuItem(title: "Nenhuma janela fixada", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        for entry in entries {
            let item = NSMenuItem(title: "Desafixar \(entry.title) · \(entry.modeName)", action: #selector(unpinAction(_:)), keyEquivalent: "")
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
    @objc private func cinemaAction() { toggleFocused(cinema: true) }
    @objc private func clearAction() { unpinAll() }
    @objc private func unpinAction(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? Key else { return }
        unpin(key)
    }
}

// Inspired by TopPin's AX-only fallback (MIT, EnjoyFX/TopPin).
// Unlike a floating layer, AXRaise is best effort and does not change WindowServer levels.
@MainActor
private final class OriginalPinSession {
    enum Result { case ok, covered, gone }
    static let coveredMessage = "O macOS não manteve a janela acima de todas as outras. O Pin continuará tentando sem roubar o foco."
    let entry: OrbitPinController.Entry
    let source: WindowInfo
    private var ticks = 0
    private var coveredTicks = 0

    init(entry: OrbitPinController.Entry, source: WindowInfo) {
        self.entry = entry
        self.source = source
    }

    func raise() -> AXError {
        // Limit the latency of the AX IPC to an unresponsive window.
        let element = source.axElement
        _ = AXUIElementSetMessagingTimeout(element, 0.15)
        defer { _ = AXUIElementSetMessagingTimeout(element, 0) }
        return AXUIElementPerformAction(element, kAXRaiseAction as CFString)
    }

    func refresh() -> Result {
        guard AXIsProcessTrusted(), !source.ownerApp.isTerminated, !source.ownerApp.isHidden,
              !WindowUtil.isAppFiltered(source.app), !WindowUtil.isAppFiltered(source.ownerApp) else { return .gone }
        ticks += 1
        if ticks % 4 == 0 {
            // A different Space can temporarily hide a window; only remove on actual invalidation.
            let element = source.axElement
            _ = AXUIElementSetMessagingTimeout(element, 0.15)
            var value: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(element, kAXMinimizedAttribute as CFString, &value)
            _ = AXUIElementSetMessagingTimeout(element, 0)
            if status == .invalidUIElement || (status == .success && (value as? Bool) == true) { return .gone }
            if status == .success, let id = try? element.cgWindowId(), id != entry.id.windowID { return .gone }
        }
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let index = windows.firstIndex(where: {
                  ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == entry.id.windowID &&
                  ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == entry.id.pid
              }),
              let bounds = windowBounds(windows[index]) else {
            coveredTicks = 0
            return .ok
        }
        let level = (windows[index][kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
        let covered = windows.prefix(index).contains { item in
            // Never fight menu bars, floating palettes, the Dock or system overlays.
            guard (item[kCGWindowLayer as String] as? NSNumber)?.intValue == level,
                  let other = windowBounds(item),
                  (item[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 > 0.05 else { return false }
            let overlap = bounds.intersection(other)
            return !overlap.isNull && overlap.width >= 2 && overlap.height >= 2
        }
        guard covered else { coveredTicks = 0; return .ok }
        coveredTicks = min(coveredTicks + 1, 10)
        let result = raise()
        if result == .invalidUIElement { return .gone }
        // Do not activate the owning app or synthesize clicks/keystrokes.
        return coveredTicks >= 5 || (result != .success && result != .cannotComplete) ? .covered : .ok
    }

    private func windowBounds(_ item: [String: Any]) -> CGRect? {
        guard let raw = item[kCGWindowBounds as String] as? [String: Any] else { return nil }
        return CGRect(dictionaryRepresentation: raw as CFDictionary)
    }
}

@MainActor
private final class OrbitPinSession: NSObject, ObservableObject, NSWindowDelegate {
    let entry: OrbitPinController.Entry
    let source: WindowInfo
    @Published private(set) var image: CGImage?
    @Published var opacity = 1.0
    @Published private(set) var state = "Conectando…"
    @Published private(set) var cinema: Bool
    @Published private(set) var requestedFPS: Int32
    @Published private(set) var appliedFPS: Int32 = 0
    @Published private(set) var crop = CGRect(x: 0, y: 0, width: 1, height: 1)
    private var sourceSize = CGSize.zero
    private var rateTask: Task<Void, Never>?
    private let onClose: (OrbitPinController.Key, String?) -> Void
    private var panel: NSPanel?
    private var stream: SCStream?
    private var output: OrbitPinStreamOutput?
    private var task: Task<Void, Never>?
    private var closed = false
    private let created = Date()

    init(entry: OrbitPinController.Entry, source: WindowInfo, cinema: Bool,
         onClose: @escaping (OrbitPinController.Key, String?) -> Void) {
        self.entry = entry
        self.source = source
        self.cinema = cinema
        self.requestedFPS = cinema ? 30 : 15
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
        panel.titleVisibility = cinema ? .hidden : .visible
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
        sourceSize = window.frame.size
        let initialRate = requestedFPS
        let config = configuration(rate: initialRate)
        let sink = OrbitPinStreamOutput(onFrame: { [weak self] frame, consumed in
            Task { @MainActor in
                defer { consumed() }
                guard let self, !self.closed else { return }
                self.image = frame
                if self.state == "Conectando…" { self.state = "Ao vivo" }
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
            appliedFPS = initialRate
            updateRateIfNeeded()
        } catch {
            try? await candidate.stopCapture()
            if !closed { fail("Não foi possível iniciar a captura: \(error.localizedDescription)") }
        }
    }

    private func configuration(rate: Int32) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        let maxDimension: CGFloat = rate == 30 ? 1920 : 1280
        let scale = min(2, maxDimension / max(1, max(sourceSize.width, sourceSize.height)))
        config.width = max(1, Int(sourceSize.width * scale))
        config.height = max(1, Int(sourceSize.height * scale))
        config.minimumFrameInterval = CMTime(value: 1, timescale: rate)
        config.queueDepth = 3
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        config.capturesAudio = false
        config.scalesToFit = true
        return config
    }

    func setCinema(_ enabled: Bool) {
        guard !closed else { return }
        cinema = enabled
        panel?.titleVisibility = enabled ? .hidden : .visible
        setRate(enabled ? 30 : 15)
    }

    func setRate(_ rate: Int32) {
        guard !closed, (cinema ? [Int32(30), Int32(60)] : [Int32(15)]).contains(rate) else { return }
        requestedFPS = rate
        updateRateIfNeeded()
    }

    private func updateRateIfNeeded() {
        guard !closed, rateTask == nil, let stream, requestedFPS != appliedFPS else { return }
        rateTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.rateTask = nil }
            while !self.closed, !Task.isCancelled, self.requestedFPS != self.appliedFPS {
                let rate = self.requestedFPS
                do {
                    try await stream.updateConfiguration(self.configuration(rate: rate))
                    guard !self.closed, !Task.isCancelled else { return }
                    self.appliedFPS = rate
                    self.state = "Ao vivo"
                } catch {
                    guard !self.closed else { return }
                    self.requestedFPS = self.appliedFPS
                    self.state = "Não foi possível alterar FPS"
                    return
                }
            }
        }
    }

    func setCrop(_ rect: CGRect) {
        let bounded = rect.standardized.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !bounded.isNull, bounded.width >= 0.04, bounded.height >= 0.04 else { return }
        crop = bounded
    }

    func resetCrop() { crop = CGRect(x: 0, y: 0, width: 1, height: 1) }

    func cropPreset(_ ratio: CGFloat) {
        guard let image, image.width > 0, image.height > 0 else { return }
        let fullRatio = CGFloat(image.width) / CGFloat(image.height)
        let width = min(1, ratio / fullRatio)
        let height = min(1, fullRatio / ratio)
        setCrop(CGRect(x: (1 - width) / 2, y: (1 - height) / 2, width: width, height: height))
    }

    func displayedImage(_ original: CGImage) -> CGImage {
        guard cinema, crop.width < 1 || crop.height < 1 else { return original }
        let width = CGFloat(original.width)
        let height = CGFloat(original.height)
        let region = CGRect(x: crop.minX * width, y: crop.minY * height,
                            width: crop.width * width, height: crop.height * height)
            .integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        return original.cropping(to: region) ?? original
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
        rateTask?.cancel()
        rateTask = nil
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
    private let onFrame: (CGImage, @escaping () -> Void) -> Void
    private let onStop: () -> Void
    private let pendingLock = NSLock()
    private var pending = false

    init(onFrame: @escaping (CGImage, @escaping () -> Void) -> Void, onStop: @escaping () -> Void) {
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
        // Drop frames under load rather than accumulate a UI backlog.
        pendingLock.lock()
        guard !pending else { pendingLock.unlock(); return }
        pending = true
        pendingLock.unlock()
        var image: CGImage?
        VTCreateCGImageFromCVPixelBuffer(pixelBuffer, options: nil, imageOut: &image)
        if let image {
            onFrame(image) { [weak self] in self?.finishFrame() }
        } else {
            finishFrame()
        }
    }

    private func finishFrame() {
        pendingLock.lock()
        pending = false
        pendingLock.unlock()
    }
}

private struct OrbitPinContent: View {
    @ObservedObject var session: OrbitPinSession
    @State private var hovered = false
    @State private var editingCrop = false
    private let glacier = Color(red: 167/255, green: 201/255, blue: 246/255)

    var body: some View {
        VStack(spacing: 0) {
            if session.cinema {
                cinemaSurface
            } else {
                imageSurface
                HStack(spacing: 9) {
                    Image(systemName: "pin.fill").foregroundStyle(glacier)
                    Text(session.entry.title).lineLimit(1).font(.caption.weight(.medium))
                    Spacer(minLength: 4)
                    Slider(value: Binding(get: { session.opacity }, set: { session.setOpacity($0) }), in: 0.35...1)
                        .frame(width: 58).accessibilityLabel("Opacidade")
                    Button { session.setCinema(true) } label: { Image(systemName: "pip.enter") }
                        .buttonStyle(.borderless).help("Modo Cinema").accessibilityLabel("Modo Cinema")
                    originalButton
                    closeButton
                }
                .padding(10)
                .background(Color(red: 23/255, green: 33/255, blue: 49/255))
            }
        }
        .preferredColorScheme(.dark)
    }

    private var imageSurface: some View {
        ZStack {
            Color.black
            if let image = session.image {
                Image(decorative: session.displayedImage(image), scale: 1).resizable().scaledToFit()
            } else {
                VStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(session.state).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var cinemaSurface: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                if editingCrop, let image = session.image {
                    OrbitPinCropEditor(image: image, initial: session.crop) { rect in
                        session.setCrop(rect)
                    }
                } else {
                    imageSurface
                }
                if !editingCrop && (hovered || session.image == nil) {
                    VStack {
                        HStack {
                            Label("Cinema", systemImage: "pip.fill").font(.caption.weight(.semibold))
                            Spacer()
                            Text(session.state == "Ao vivo" && session.appliedFPS > 0 ? "\(session.appliedFPS) FPS alvo" : session.state)
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        .padding(9)
                        .background(Color.black.opacity(0.66))
                        Spacer(minLength: 0)
                        cinemaControls
                    }
                }
            }
            if editingCrop {
                HStack(spacing: 10) {
                    Text("Arraste para selecionar o vídeo").font(.caption).lineLimit(1)
                    Spacer(minLength: 0)
                    Button("16:9") { session.cropPreset(16.0 / 9.0); editingCrop = false }
                        .buttonStyle(.borderless)
                    Button("Limpar") { session.resetCrop(); editingCrop = false }
                        .buttonStyle(.borderless)
                    Button("Concluir") { editingCrop = false }.buttonStyle(.borderedProminent)
                }
                .padding(8)
                .background(Color.black)
            }
        }
        .background(Color.black)
        .onHover { hovered = $0 }
        .contextMenu {
            Button("Fixar janela original") { editingCrop = false; OrbitPinController.shared.pinOriginal(session.source) }
            Button("Recortar vídeo") { editingCrop = true }.disabled(session.image == nil)
            Button("Restaurar imagem inteira") { session.resetCrop(); editingCrop = false }
            Divider()
            Button("30 FPS (equilibrado)") { session.setRate(30) }
            Button("60 FPS (fluido)") { session.setRate(60) }
            Divider()
            Button("Abrir original") { session.revealSource() }
            Button("Desafixar") { OrbitPinController.shared.unpin(session.entry.id) }
        }
    }

    private var cinemaControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                ratePicker
                cropButton
                Button { OrbitPinController.shared.pinOriginal(session.source) } label: { Image(systemName: "pip.exit") }
                    .buttonStyle(.borderless).help("Fixar janela original").accessibilityLabel("Fixar janela original")
                Spacer(minLength: 2)
                originalButton
                closeButton
            }
            HStack(spacing: 8) {
                cropButton
                originalButton
                closeButton
            }
        }
        .padding(10)
        .background(Color.black.opacity(0.76))
    }

    private var ratePicker: some View {
        Picker("FPS", selection: Binding(get: { session.requestedFPS }, set: { session.setRate($0) })) {
            Text("30").tag(Int32(30))
            Text("60").tag(Int32(60))
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 76)
        .help("Taxa de captura desejada")
        .accessibilityLabel("Taxa de captura")
    }

    private var cropButton: some View {
        Button { editingCrop = true } label: { Image(systemName: "crop") }
            .buttonStyle(.borderless).disabled(session.image == nil)
            .help("Recortar vídeo").accessibilityLabel("Recortar vídeo")
    }

    private var originalButton: some View {
        Button { session.revealSource() } label: { Image(systemName: "arrow.up.right.square") }
            .buttonStyle(.borderless).help("Abrir janela original").accessibilityLabel("Abrir janela original")
    }

    private var closeButton: some View {
        Button { OrbitPinController.shared.unpin(session.entry.id) } label: { Image(systemName: "xmark") }
            .buttonStyle(.borderless).help("Desafixar").accessibilityLabel("Desafixar")
    }
}

private struct OrbitPinCropEditor: View {
    let image: CGImage
    let initial: CGRect
    let onChange: (CGRect) -> Void
    @State private var selection: CGRect?
    private let glacier = Color(red: 167/255, green: 201/255, blue: 246/255)

    var body: some View {
        GeometryReader { proxy in
            let ratio = CGFloat(image.width) / CGFloat(max(1, image.height))
            let width = min(proxy.size.width, proxy.size.height * ratio)
            let height = width / ratio
            let rect = selection ?? initial
            ZStack {
                Image(decorative: image, scale: 1).resizable()
                    .frame(width: width, height: height)
                Path { path in
                    path.addRect(CGRect(x: 0, y: 0, width: width, height: height))
                    path.addRect(CGRect(x: rect.minX * width, y: rect.minY * height,
                                        width: rect.width * width, height: rect.height * height))
                }.fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
                Rectangle().strokeBorder(glacier, lineWidth: 2)
                    .frame(width: rect.width * width, height: rect.height * height)
                    .position(x: rect.midX * width, y: rect.midY * height)
            }
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .local)
                .onChanged { value in
                    guard width > 0, height > 0 else { return }
                    selection = normalized(value.startLocation, value.location, width: width, height: height)
                }
                .onEnded { value in
                    guard width > 0, height > 0 else { return }
                    let rect = normalized(value.startLocation, value.location, width: width, height: height)
                    if rect.width >= 0.04 && rect.height >= 0.04 {
                        selection = rect
                        onChange(rect)
                    } else { selection = nil }
                })
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .background(Color.black)
    }

    private func normalized(_ a: CGPoint, _ b: CGPoint, width: CGFloat, height: CGFloat) -> CGRect {
        let x1 = min(1, max(0, a.x / width))
        let y1 = min(1, max(0, a.y / height))
        let x2 = min(1, max(0, b.x / width))
        let y2 = min(1, max(0, b.y / height))
        return CGRect(x: min(x1, x2), y: min(y1, y2), width: abs(x2 - x1), height: abs(y2 - y1))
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

            Text("Pin mantém uma janela original por Acessibilidade, sem captura nem ativação forçada; o resultado depende do aplicativo e pode haver sobreposição momentânea. Cinema é independente: até quatro espelhos com recorte manual e 30/60 FPS alvo. Ambos encerram ao bloquear ou suspender o Mac.")
                .font(.caption).foregroundStyle(.secondary)
            if shortcutEnabled && !pins.shortcutAvailable {
                Text("Atalho indisponível. Use o menu Orbit Pin.").font(.caption).foregroundStyle(.orange)
            }
            if pins.entries.isEmpty {
                Text("Nenhuma janela fixada").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(pins.entries) { entry in
                LabeledContent {
                    Button("Desafixar") { pins.unpin(entry.id) }.buttonStyle(.settings)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.title).lineLimit(1)
                        Text(entry.modeName).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if !pins.entries.isEmpty {
                Button("Desafixar todas") { pins.unpinAll() }.buttonStyle(.settings)
            }
            if !pins.message.isEmpty { Text(pins.message).font(.caption).foregroundStyle(.secondary) }
        }
    }
}
