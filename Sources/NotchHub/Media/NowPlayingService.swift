import AppKit
import SwiftUI

enum MediaSource: Equatable {
    case appleMusic, spotify, youtubeMusic, browser(String), other(String), none

    var color: Color {
        switch self {
        case .appleMusic: return Theme.appleMusic
        case .spotify: return Theme.spotify
        case .youtubeMusic: return Theme.youtube
        case .browser: return Theme.accent
        case .other, .none: return .white
        }
    }

    var icon: String {
        switch self {
        case .appleMusic: return "music.note"
        case .spotify: return "dot.radiowaves.left.and.right"
        case .youtubeMusic: return "play.rectangle.fill"
        case .browser: return "globe"
        case .other, .none: return "music.quarternote.3"
        }
    }

    static let browserIDs: Set<String> = [
        "com.apple.Safari", "com.google.Chrome", "com.google.Chrome.canary", "company.thebrowser.Browser",
        "org.mozilla.firefox", "com.microsoft.edgemac", "com.brave.Browser", "com.operasoftware.Opera",
        "com.vivaldi.Vivaldi", "app.zen-browser.zen", "com.kagi.kagimacOS", "com.apple.WebKit.GPU",
    ]
}

struct NowPlayingInfo: Equatable {
    var title = ""
    var artist = ""
    var album = ""
    var duration: Double = 0
    /// Elapsed time at `timestamp`.
    var elapsed: Double = 0
    var timestamp = Date()
    var isPlaying = false
    var bundleID = ""
    var parentBundleID = ""
    var artwork: NSImage?
    var shuffle = false
    var repeatOn = false
    var source: MediaSource = .none
    var sourceName = ""

    var hasContent: Bool { !title.isEmpty }

    func elapsedNow(at date: Date = Date()) -> Double {
        let e = isPlaying ? elapsed + date.timeIntervalSince(timestamp) : elapsed
        return duration > 0 ? min(max(0, e), duration) : max(0, e)
    }

    static func == (a: NowPlayingInfo, b: NowPlayingInfo) -> Bool {
        a.title == b.title && a.artist == b.artist && a.album == b.album && a.duration == b.duration &&
            a.elapsed == b.elapsed && a.isPlaying == b.isPlaying && a.bundleID == b.bundleID &&
            a.shuffle == b.shuffle && a.repeatOn == b.repeatOn && a.artwork === b.artwork
    }
}

/// System "Now Playing" via the bundled mediaremote-adapter (perl + helper framework),
/// with an AppleScript fallback for Music.app and Spotify.app.
final class NowPlayingService: ObservableObject {
    static let shared = NowPlayingService()

    @Published var info = NowPlayingInfo()

    private var process: Process?
    private var buffer = Data()
    private var state: [String: Any] = [:]
    private var restartCount = 0
    private var fallbackTimer: Timer?
    private var usingFallback = false
    private var lastAdapterData = Date.distantPast

    private var scriptURL: URL? { Bundle.main.url(forResource: "mediaremote-adapter", withExtension: "pl") }
    private var frameworkURL: URL? {
        Bundle.main.privateFrameworksURL?.appendingPathComponent("MediaRemoteAdapter.framework")
    }

    func start() {
        Self.killOrphanedAdapters()
        startAdapter()
        // If the adapter never produces data, poll Music/Spotify via AppleScript.
        fallbackTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.fallbackTick()
        }
    }

    func stop() {
        process?.terminationHandler = nil
        process?.terminate()
        process = nil
    }

    // MARK: Adapter

    /// Helpers left by an earlier NotchHub that crashed or was killed (their parent is
    /// launchd now). Ends them so they don't pile up.
    private static func killOrphanedAdapters() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-axo", "pid=,ppid=,command="]
        let pipe = Pipe(); p.standardOutput = pipe
        guard (try? p.run()) != nil else { return }
        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        p.waitUntilExit()
        for line in out.split(separator: "\n") where line.contains("mediaremote-adapter.pl") && line.contains(" stream ") {
            let f = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard f.count == 3, let pid = Int32(f[0]), f[1] == "1" else { continue }
            kill(pid, SIGTERM)
        }
    }

    private func startAdapter() {
        guard let script = scriptURL, let fw = frameworkURL,
              FileManager.default.fileExists(atPath: fw.path) else {
            NSLog("NotchHub: mediaremote-adapter not bundled, using AppleScript fallback")
            usingFallback = true
            return
        }
        let p = Process()
        // The helper runs under a tiny shell watchdog that ends it when NotchHub goes away
        // (crash, force quit) or when the shell itself is terminated; otherwise a perl
        // process was left behind after every unexpected exit.
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", """
            /usr/bin/perl "$0" "$1" stream --micros --debounce=50 & c=$!
            trap 'kill $c 2>/dev/null; exit 0' TERM INT HUP
            while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null && kill -0 $c 2>/dev/null; do sleep 2; done
            kill $c 2>/dev/null
            """, script.path, fw.path]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            DispatchQueue.main.async { self?.consume(data) }
        }
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.restartCount += 1
                if self.restartCount < 5 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.startAdapter() }
                } else {
                    self.usingFallback = true
                }
            }
        }
        do {
            try p.run()
            process = p
        } catch {
            NSLog("NotchHub: failed to start adapter: \(error)")
            usingFallback = true
        }
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer.subdata(in: buffer.startIndex..<nl)
            buffer.removeSubrange(buffer.startIndex...nl)
            guard !line.isEmpty,
                  let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let payload = obj["payload"] as? [String: Any] else { continue }
            lastAdapterData = Date()
            usingFallback = false
            let diff = obj["diff"] as? Bool ?? false
            if diff {
                for (k, v) in payload {
                    if v is NSNull { state.removeValue(forKey: k) } else { state[k] = v }
                }
            } else {
                state = payload
            }
            applyAdapterState()
        }
    }

    private var lastArtworkString: String?
    private var cachedArtwork: NSImage?

    private func applyAdapterState() {
        var n = NowPlayingInfo()
        n.title = state["title"] as? String ?? ""
        n.artist = state["artist"] as? String ?? ""
        n.album = state["album"] as? String ?? ""
        n.duration = (state["durationMicros"] as? Double ?? 0) / 1_000_000
        n.elapsed = (state["elapsedTimeMicros"] as? Double ?? 0) / 1_000_000
        if let ts = state["timestampEpochMicros"] as? Double {
            n.timestamp = Date(timeIntervalSince1970: ts / 1_000_000)
        }
        n.isPlaying = state["playing"] as? Bool ?? false
        n.bundleID = state["bundleIdentifier"] as? String ?? ""
        n.parentBundleID = state["parentApplicationBundleIdentifier"] as? String ?? ""
        n.shuffle = (state["shuffleMode"] as? Int ?? 1) > 1
        n.repeatOn = (state["repeatMode"] as? Int ?? 1) > 1
        if let art = state["artworkData"] as? String {
            if art != lastArtworkString {
                lastArtworkString = art
                cachedArtwork = Data(base64Encoded: art).flatMap(NSImage.init(data:)).flatMap { $0.isBlankArtwork ? nil : $0 }
            }
            n.artwork = cachedArtwork
        } else if n.title == info.title && n.artist == info.artist {
            n.artwork = info.artwork // artwork often arrives late; keep the previous one for the same track
        }
        resolveSource(&n)
        publish(n)
    }

    private func publish(_ n: NowPlayingInfo) {
        if n != info { info = n }
        NotchController.shared.refreshLiveActivity()
        LyricsService.shared.trackChanged(n)
    }

    private func resolveSource(_ n: inout NowPlayingInfo) {
        let id = n.parentBundleID.isEmpty ? n.bundleID : n.parentBundleID
        switch id {
        case "com.apple.Music", "com.apple.iTunes":
            n.source = .appleMusic
            n.sourceName = "Apple Music"
        case "com.spotify.client":
            n.source = .spotify
            n.sourceName = "Spotify"
        case let x where x.lowercased().contains("youtube") || x.contains("th-ch"):
            n.source = .youtubeMusic
            n.sourceName = "YouTube Music"
        case let x where MediaSource.browserIDs.contains(x):
            let name = Self.appName(for: x) ?? L.t("media.browser")
            n.source = .browser(name)
            n.sourceName = name
        default:
            let name = Self.appName(for: id) ?? id
            n.source = id.isEmpty ? .none : .other(name)
            n.sourceName = name
        }
    }

    static func appName(for bundleID: String) -> String? {
        guard !bundleID.isEmpty,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    // MARK: Controls

    /// Sends an explicit Play (0) or Pause (1): many sources (Safari / web players,
    /// YouTube) don't support MediaRemote's TogglePlayPause (2) and ignore it.
    func togglePlayPause() {
        let wasPlaying = info.isPlaying
        command(wasPlaying ? 1 : 0, appleScript: "playpause")
        // Show the new state at once; the adapter's stream confirms it shortly after.
        var n = info
        n.elapsed = n.elapsedNow()
        n.timestamp = Date()
        n.isPlaying = !wasPlaying
        info = n
        NotchController.shared.refreshLiveActivity()
    }
    func next() { command(4, appleScript: "next track") }
    func previous() { command(5, appleScript: "previous track") }

    func toggleShuffle() {
        runAdapter(["shuffle", info.shuffle ? "1" : "3"])
    }

    func toggleRepeat() {
        runAdapter(["repeat", info.repeatOn ? "1" : "3"])
    }

    func seek(to seconds: Double) {
        runAdapter(["seek", String(Int(seconds * 1_000_000))])
        var n = info
        n.elapsed = seconds
        n.timestamp = Date()
        info = n
    }

    private func command(_ id: Int, appleScript verb: String) {
        if usingFallback, let app = fallbackApp {
            runAppleScript("tell application \"\(app)\" to \(verb)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.fallbackTick(force: true) }
        } else {
            runAdapter(["send", String(id)])
        }
    }

    private func runAdapter(_ args: [String]) {
        guard let script = scriptURL, let fw = frameworkURL else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [script.path, fw.path] + args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }

    // MARK: AppleScript fallback (Music.app / Spotify.app)

    private var fallbackApp: String? {
        let running = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        if running.contains("com.spotify.client") { return "Spotify" }
        if running.contains("com.apple.Music") { return "Music" }
        return nil
    }

    private func fallbackTick(force: Bool = false) {
        let adapterSilent = Date().timeIntervalSince(lastAdapterData) > 6
        guard usingFallback || (force && adapterSilent) else { return }
        guard let app = fallbackApp else {
            if info.hasContent { publish(NowPlayingInfo()) }
            return
        }
        let script = """
        tell application "\(app)"
            if player state is stopped then return "STOPPED"
            set t to current track
            set s to (player state as text)
            return (name of t) & "||" & (artist of t) & "||" & (album of t) & "||" & (duration of t) & "||" & (player position) & "||" & s
        end tell
        """
        guard let out = runAppleScript(script), out != "STOPPED" else {
            if info.hasContent { publish(NowPlayingInfo()) }
            return
        }
        let parts = out.components(separatedBy: "||")
        guard parts.count >= 6 else { return }
        var n = NowPlayingInfo()
        n.title = parts[0]
        n.artist = parts[1]
        n.album = parts[2]
        let dur = Double(parts[3].replacingOccurrences(of: ",", with: ".")) ?? 0
        n.duration = app == "Spotify" ? dur / 1000 : dur
        n.elapsed = Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0
        n.timestamp = Date()
        n.isPlaying = parts[5].lowercased().contains("playing")
        n.bundleID = app == "Spotify" ? "com.spotify.client" : "com.apple.Music"
        if n.title == info.title { n.artwork = info.artwork }
        resolveSource(&n)
        publish(n)
    }

    @discardableResult
    private func runAppleScript(_ source: String) -> String? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil ? result?.stringValue : nil
    }
}
