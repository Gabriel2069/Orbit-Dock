import AppKit
import Combine
import Foundation
import Darwin
import CryptoKit

final class MediaRemoteService: ObservableObject {
    static let shared = MediaRemoteService()

    private let controller = OrbitMediaController()

    @Published private(set) var activeBundleIdentifier: String?
    @Published private(set) var activeAppName: String?
    @Published private(set) var title: String = ""
    @Published private(set) var artist: String = ""
    @Published private(set) var album: String = ""
    @Published private(set) var artwork: NSImage?
    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var playbackRate: Double = 0
    @Published private(set) var elapsedTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0

    let trackInfoDidChange = PassthroughSubject<Void, Never>()

    private var isActive = false
    private var lastSeekTime: Date?
    private let seekDebounceInterval: TimeInterval = 1.5

    private var currentTrackInfo: OrbitTrackInfo?

    /// After a seek or pause, we interpolate locally instead of trusting the feed's reported
    /// position, which is briefly unreliable around transitions. A moving base (rate > 0) is honored
    /// only until `seekDebounceInterval` lapses; a paused base (rate 0) is held until playback
    /// resumes, since the feed's paused elapsed stays unreliable (it reports 0 or stale values).
    private var seekBase: (position: TimeInterval, date: Date, rate: Double)?

    /// After we issue a play/pause, the feed emits a few events still carrying the previous state.
    /// We record the state we asked for and ignore contradicting reports until the feed confirms it
    /// (or `seekDebounceInterval` lapses).
    private var playbackIntent: (isPlaying: Bool, date: Date)?

    private var resyncWork: DispatchWorkItem?

    var interpolatedElapsedTime: TimeInterval {
        if let seek = seekBase, seek.rate == 0 || isWithinSeekWindow {
            return max(0, seek.position + Date().timeIntervalSince(seek.date) * seek.rate)
        }
        return currentTrackInfo?.payload.currentElapsedTime ?? 0
    }

    private var isWithinSeekWindow: Bool {
        lastSeekTime.map { Date().timeIntervalSince($0) < seekDebounceInterval } ?? false
    }

    var hasActiveMedia: Bool { !title.isEmpty }

    var isUniversalSource: Bool {
        guard let id = activeBundleIdentifier else { return false }
        return id != spotifyAppIdentifier && id != appleMusicAppIdentifier
    }

    func matchesMediaSource(bundleIdentifier: String?) -> Bool {
        guard hasActiveMedia, let bundleIdentifier else { return false }

        if activeBundleIdentifier == bundleIdentifier {
            return true
        }

        if normalizedContains(activeBundleIdentifier, bundleIdentifier) ||
            normalizedContains(bundleIdentifier, activeBundleIdentifier)
        {
            return true
        }

        guard let dockAppName = appDisplayName(for: bundleIdentifier) else {
            return false
        }
        return normalizedContains(activeAppName, dockAppName) ||
            normalizedContains(dockAppName, activeAppName)
    }

    private init() {
        setupController()
    }

    private func setupController() {
        controller.onTrackInfoReceived = { [weak self] trackInfo in
            DispatchQueue.main.async {
                self?.handleTrackInfo(trackInfo)
            }
        }
    }

    func activate() {
        guard !isActive else { return }
        isActive = true
        controller.startListening()
    }

    func deactivate() {
        guard isActive else { return }
        isActive = false
        controller.stopListening()
        resyncWork?.cancel()
        resyncWork = nil
        lastSeekTime = nil
        clearState()
    }

    // MARK: - Playback Controls

    func togglePlayPause() {
        beginPlaybackIntent(targetIsPlaying: !isPlaying)
        controller.togglePlayPause()
    }

    func play() {
        beginPlaybackIntent(targetIsPlaying: true)
        controller.play()
    }

    func pause() {
        beginPlaybackIntent(targetIsPlaying: false)
        controller.pause()
    }

    /// Optimistically applies a play/pause: records the expected state and pins the elapsed time so
    /// the feed's transient transition events don't flicker the state or jump the time.
    private func beginPlaybackIntent(targetIsPlaying: Bool) {
        let now = Date()
        let rate = targetIsPlaying ? (playbackRate > 0 ? playbackRate : 1.0) : 0.0
        playbackIntent = (isPlaying: targetIsPlaying, date: now)
        lastSeekTime = now
        seekBase = (position: interpolatedElapsedTime, date: now, rate: rate)
        isPlaying = targetIsPlaying
        playbackRate = rate
        resyncTrackInfo()
    }

    /// Pulls a fresh authoritative snapshot shortly after a command so the gate converges onto the
    /// player's real position promptly, instead of waiting for it to emit a state-change event.
    private func resyncTrackInfo() {
        resyncWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.controller.getTrackInfo { [weak self] info in
                guard let info else { return }
                self?.handleTrackInfo(info)
            }
        }
        resyncWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    func nextTrack() {
        elapsedTime = 0
        controller.nextTrack()
    }

    func previousTrack() {
        elapsedTime = 0
        controller.previousTrack()
    }

    func seek(to seconds: TimeInterval) {
        let now = Date()
        lastSeekTime = now
        seekBase = (position: seconds, date: now, rate: playbackRate)
        elapsedTime = seconds
        controller.setTime(seconds: seconds)
    }

    // MARK: - Private

    private func handleTrackInfo(_ trackInfo: OrbitTrackInfo?) {
        guard isActive else { return }
        guard let trackInfo else {
            clearState()
            return
        }

        let payload = trackInfo.payload
        let priorElapsed = interpolatedElapsedTime // capture before currentTrackInfo updates
        currentTrackInfo = trackInfo

        // Trust the explicit isPlaying flag: on the first pause event the player still reports a
        // playbackRate of 1.0, so deriving the state from the rate would misread a pause as playing.
        var incomingIsPlaying = payload.isPlaying ?? ((payload.playbackRate ?? 0) > 0)
        var incomingRate = incomingIsPlaying ? (payload.playbackRate ?? 1.0) : 0.0
        let incomingDuration = (payload.durationMicros ?? 0) / 1_000_000.0
        let incomingElapsed = payload.currentElapsedTime ?? 0

        // While a play/pause we issued is settling, ignore reports that contradict it; accept and
        // clear the intent once the feed confirms it (or the window lapses).
        if let intent = playbackIntent {
            if incomingIsPlaying == intent.isPlaying || Date().timeIntervalSince(intent.date) >= seekDebounceInterval {
                playbackIntent = nil
            } else {
                incomingIsPlaying = isPlaying
                incomingRate = playbackRate
            }
        }

        let sameSource = payload.bundleIdentifier == activeBundleIdentifier
        let sameTrack = sameSource && payload.title == title && payload.artist == artist

        // Manage the local position base across transitions. While paused, hold the pre-pause
        // position (the feed's paused elapsed is unreliable). On resume, converge the optimistic
        // pin onto the feed's live position the moment the player genuinely reports playing, so the
        // elapsed time doesn't jump when the pin's window lapses onto the feed; `lastSeekTime` is
        // left untouched so the window still expires on schedule, now onto a matching line.
        if incomingIsPlaying {
            if let base = seekBase, base.rate != 0, payload.isPlaying == true, sameTrack {
                seekBase = (position: incomingElapsed, date: Date(), rate: incomingRate)
            } else if seekBase?.rate == 0 {
                seekBase = nil
            }
        } else if isPlaying, sameTrack {
            lastSeekTime = Date()
            seekBase = (position: priorElapsed, date: Date(), rate: 0)
        }

        let shouldIgnorePosition = seekBase?.rate == 0 || isWithinSeekWindow
        if !shouldIgnorePosition {
            seekBase = nil
        }

        let resolvedArtwork: NSImage? = if let incoming = payload.artwork {
            incoming
        } else if sameTrack {
            artwork
        } else {
            nil
        }

        let metadataChanged = payload.title != title ||
            payload.artist != artist ||
            payload.album != album ||
            payload.applicationName != activeAppName ||
            payload.bundleIdentifier != activeBundleIdentifier ||
            incomingDuration != duration ||
            incomingRate != playbackRate ||
            resolvedArtwork !== artwork

        if metadataChanged {
            activeBundleIdentifier = payload.bundleIdentifier
            activeAppName = payload.applicationName
            title = payload.title ?? ""
            artist = payload.artist ?? ""
            album = payload.album ?? ""
            playbackRate = incomingRate
            isPlaying = incomingIsPlaying
            duration = incomingDuration
            artwork = resolvedArtwork
        } else if incomingRate != playbackRate {
            playbackRate = incomingRate
            isPlaying = incomingIsPlaying
        }

        if !shouldIgnorePosition {
            elapsedTime = incomingElapsed
        }

        trackInfoDidChange.send()
    }

    private func normalizedContains(_ haystack: String?, _ needle: String?) -> Bool {
        guard let haystack, let needle else { return false }
        let normalizedHaystack = haystack.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedNeedle = needle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedHaystack.isEmpty, !normalizedNeedle.isEmpty else { return false }
        return normalizedHaystack.contains(normalizedNeedle)
    }

    private func appDisplayName(for bundleIdentifier: String) -> String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
            .flatMap { Bundle(url: $0) }
            .flatMap {
                $0.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ??
                    $0.object(forInfoDictionaryKey: "CFBundleName") as? String
            }
    }

    private func clearState() {
        currentTrackInfo = nil
        seekBase = nil
        playbackIntent = nil
        activeBundleIdentifier = nil
        activeAppName = nil
        title = ""
        artist = ""
        album = ""
        artwork = nil
        isPlaying = false
        playbackRate = 0
        elapsedTime = 0
        duration = 0
    }
}

/* The privileged UI process never links or dlopens the media bridge.
   The existing system Perl helper communicates only through stdin/stdout. */
private struct OrbitTrackInfo: Decodable {
    let payload: Payload
    struct Payload: Decodable {
        let title: String?
        let artist: String?
        let album: String?
        let isPlaying: Bool?
        let durationMicros: Double?
        let elapsedTimeMicros: Double?
        let timestampEpochMicros: Double?
        let applicationName: String?
        let bundleIdentifier: String?
        let artworkDataBase64: String?
        let playbackRate: Double?

        var artwork: NSImage? {
            guard let encoded = artworkDataBase64, encoded.count <= 6_000_000,
                  let data = Data(base64Encoded: encoded) else { return nil }
            return NSImage(data: data)
        }
        var currentElapsedTime: TimeInterval? {
            guard let elapsed = elapsedTimeMicros, elapsed.isFinite else { return nil }
            let position = elapsed / 1_000_000
            guard isPlaying == true, let timestamp = timestampEpochMicros, timestamp.isFinite,
                  let rate = playbackRate, rate.isFinite else { return position }
            return max(0, position + (Date().timeIntervalSince1970 - timestamp / 1_000_000) * rate)
        }
    }
}

private final class OrbitMediaController {
    var onTrackInfoReceived: ((OrbitTrackInfo?) -> Void)?
    private var listener: Process?
    private var input: Pipe?
    private var output: Pipe?
    private var generation = UUID()
    private var buffer = Data()
    private static let maxLine = 8 * 1024 * 1024
    private var wanted = false
    private var retryCount = 0

    private static func makeProcess(_ arguments: [String]) -> Process? {
        let root = Bundle.main.bundleURL.resolvingSymlinksInPath()
        let script = root.appendingPathComponent("Contents/Resources/orbit-media.pl")
        let library = root.appendingPathComponent("Contents/Helpers/OrbitMediaBridge.dylib")
        let fm = FileManager.default
        guard fm.isReadableFile(atPath: script.path), fm.isReadableFile(atPath: library.path),
              script.resolvingSymlinksInPath().path == script.path,
              library.resolvingSymlinksInPath().path == library.path,
              verify(script, key: "OrbitMediaScriptSHA256"),
              verify(library, key: "OrbitMediaBridgeSHA256") else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [script.path, library.path] + arguments
        // No inherited PERL5OPT, PERL5LIB, DYLD_* or shell evaluation.
        process.environment = ["PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8"]
        process.standardError = FileHandle.nullDevice
        return process
    }

    private static func verify(_ url: URL, key: String) -> Bool {
        guard let expected = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              expected.count == 64,
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size > 0, size <= 16 * 1024 * 1024,
              let data = try? Data(contentsOf: url) else { return false }
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return actual == expected
    }

    static func smokeTest() -> Bool {
        guard makeProcess(["get"]) != nil else { return false }
        let fixture = Data(#"{"payload":{"title":"Orbit test","isPlaying":false,"elapsedTimeMicros":1250000,"durationMicros":10000000}}"#.utf8)
        guard let decoded = try? JSONDecoder().decode(OrbitTrackInfo.self, from: fixture) else { return false }
        return decoded.payload.title == "Orbit test" && decoded.payload.currentElapsedTime == 1.25
    }

    func startListening() {
        wanted = true
        retryCount = 0
        launchListener()
    }

    private func launchListener() {
        guard wanted, listener == nil, let process = Self.makeProcess(["loop"]) else { return }
        let token = UUID()
        generation = token
        let stdin = Pipe(), stdout = Pipe()
        // Prevent a closed helper pipe from delivering SIGPIPE to the UI process.
        let fd = stdin.fileHandleForWriting.fileDescriptor
        let flags = fcntl(fd, F_GETFL)
        guard flags >= 0, fcntl(fd, F_SETNOSIGPIPE, 1) == 0,
              fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else { return }
        process.standardInput = stdin
        process.standardOutput = stdout
        input = stdin
        output = stdout
        listener = process
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async {
                guard let self, self.generation == token else { return }
                if chunk.isEmpty { return }
                self.consume(chunk)
            }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.generation == token else { return }
                self.clearListener()
                self.onTrackInfoReceived?(nil)
                guard self.wanted, self.retryCount < 3 else { return }
                self.retryCount += 1
                let retryToken = self.generation
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(self.retryCount) * 2) {
                    guard self.generation == retryToken else { return }
                    self.launchListener()
                }
            }
        }
        do { try process.run() } catch { clearListener() }
    }

    private func consume(_ chunk: Data) {
        buffer.append(chunk)
        while let newline = buffer.firstIndex(of: 10) {
            let line = Data(buffer[..<newline])
            buffer.removeSubrange(...newline)
            guard line.count <= Self.maxLine else { stopListening(); return }
            if line.isEmpty { continue }
            if line == Data("NIL".utf8) { onTrackInfoReceived?(nil); continue }
            if let info = try? JSONDecoder().decode(OrbitTrackInfo.self, from: line) {
                retryCount = 0
                onTrackInfoReceived?(info)
            }
        }
        if buffer.count > Self.maxLine { stopListening() }
    }

    private func clearListener() {
        generation = UUID()
        output?.fileHandleForReading.readabilityHandler = nil
        try? input?.fileHandleForWriting.close()
        if let listener, listener.isRunning { listener.terminate() }
        listener = nil
        input = nil
        output = nil
        buffer.removeAll()
    }

    func stopListening() {
        wanted = false
        clearListener()
    }

    func getTrackInfo(_ receive: @escaping (OrbitTrackInfo?) -> Void) {
        let token = generation
        guard wanted, let process = Self.makeProcess(["get"]) else { receive(nil); return }
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardInput = FileHandle.nullDevice
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var result: OrbitTrackInfo?
            do {
                try process.run()
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5) {
                    if process.isRunning { process.terminate() }
                }
                var data = Data()
                while let chunk = try stdout.fileHandleForReading.read(upToCount: 65536), !chunk.isEmpty {
                    data.append(chunk)
                    if data.count > Self.maxLine {
                        if process.isRunning { process.terminate() }
                        break
                    }
                }
                process.waitUntilExit()
                if process.terminationStatus == 0, data.count <= Self.maxLine {
                    for line in data.split(separator: 10) {
                        if let parsed = try? JSONDecoder().decode(OrbitTrackInfo.self, from: Data(line)) {
                            result = parsed
                            break
                        }
                    }
                }
            } catch { }
            let info = result
            DispatchQueue.main.async {
                guard let self, self.wanted, self.generation == token else { return }
                receive(info)
            }
        }
    }

    private func send(_ command: String) {
        guard wanted else { return }
        if let listener, listener.isRunning, let input {
            do {
                try input.fileHandleForWriting.write(contentsOf: Data((command + "\n").utf8))
                return
            } catch { }
        }
        guard let process = Self.makeProcess(command.split(separator: " ").map(String.init)) else { return }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        do {
            try process.run()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5) {
                if process.isRunning { process.terminate() }
            }
        } catch { }
    }

    func togglePlayPause() { send("toggle_play_pause") }
    func play() { send("play") }
    func pause() { send("pause") }
    func nextTrack() { send("next_track") }
    func previousTrack() { send("previous_track") }
    func setTime(seconds: Double) {
        guard seconds.isFinite, seconds >= 0 else { return }
        send("set_time \(seconds)")
    }
}

// Used by the signed-package smoke test; never starts playback or requests permissions.
enum OrbitMediaBridgeDiagnostics {
    static func smokeTest() -> Bool { OrbitMediaController.smokeTest() }
}
