import AppKit
import SwiftUI

/// `NotchHub --snapshot <dir>` renders each notch state with sample data to PNGs
/// (offscreen, in memory only — nothing is written to the real history). Used to check
/// layouts without screen-recording permission.
enum Snapshot {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return }
        let dir = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        seed()
        EventKitService.forceGranted = true

        let model = NotchController.shared.model
        model.notchSize = CGSize(width: 185, height: 32)
        model.hasNotch = true

        func render(_ name: String, _ configure: () -> Void) {
            configure()
            let size = model.currentSize
            let root = NotchRootView()
                .environmentObject(model)
                .environmentObject(AppSettings.shared)
                .environmentObject(ClipboardStore.shared)
                .environmentObject(NowPlayingService.shared)
                .environmentObject(LyricsService.shared)
                .frame(width: size.width + 40, height: size.height + 20)
                .background(Color(white: 0.75))
            let host = NSHostingView(rootView: root)
            host.frame = NSRect(x: 0, y: 0, width: size.width + 40, height: size.height + 20)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(Double(ProcessInfo.processInfo.environment["SNAP_WAIT"] ?? "0.6") ?? 0.6))
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
            print("wrote \(name).png")
        }

        render("1-collapsed-live") { model.liveActivity = true; model.mode = .collapsed }
        render("2-toast") { model.toastText = L.f("rak.toast", "halo@contoh.com", 12); model.mode = .toast }
        render("3-rak") { model.mode = .expanded; model.module = .rak
            ClipboardStore.shared.selection = Array(ClipboardStore.shared.items.prefix(3).map(\.id).reversed()) }
        render("4-media-lyrics") { model.module = .media }
        render("5-media-nolyrics") { LyricsService.shared.lines = [] }
        let only = ProcessInfo.processInfo.environment["SNAP_ONLY"]
        for m in Module.allCases where m != .rak && m != .media && (only == nil || only == m.rawValue) {
            render("m-\(m.rawValue)") { model.module = m }
        }
        for item in ClipboardStore.shared.items { if let t = item.thumbName, t.hasPrefix("snapshot-") {
            try? FileManager.default.removeItem(at: ClipboardStore.shared.baseDir.appendingPathComponent("Thumbs/\(t)")) } }
        exit(0)
    }

    private static func seed() {
        func swatch(_ color: NSColor, _ symbol: String) -> NSImage {
            let img = NSImage(size: NSSize(width: 300, height: 300))
            img.lockFocus()
            color.setFill(); NSRect(x: 0, y: 0, width: 300, height: 300).fill()
            if let s = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 120, weight: .bold)) {
                s.draw(in: NSRect(x: 80, y: 80, width: 140, height: 140))
            }
            img.unlockFocus()
            return img
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("notchhub-snapshot")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        var items: [ClipboardItem] = [
            ClipboardItem(kind: .text, text: "halo@contoh.com", sourceApp: "Mail"),
            ClipboardItem(kind: .url, text: "https://lrclib.net/docs", sourceApp: "Safari"),
            ClipboardItem(kind: .text, text: "0812-3456-7890", sourceApp: "WhatsApp"),
            ClipboardItem(kind: .text, text: "Jl. Merdeka No. 10, Kec. Sukajadi, Kota Bandung", sourceApp: "Notes"),
            ClipboardItem(kind: .text, text: "01.234.567.8-901.000", sourceApp: "Excel"),
            ClipboardItem(kind: .text, text: "Rapat tim jam 3 sore, jangan lupa bawa laporan Q4 dan data penjualan", sourceApp: "Slack"),
        ]
        let colors: [(NSColor, String, String)] = [(.systemBlue, "photo", "Screenshot 2026-12-04.png"),
                                                    (.systemPink, "music.note", "cover.jpg"),
                                                    (.systemGreen, "leaf", "desain-final.png")]
        for (c, s, n) in colors {
            let url = tmp.appendingPathComponent(n)
            try? swatch(c, s).pngData()?.write(to: url)
            var it = ClipboardItem(kind: .file, path: url.path, sourceApp: "Finder")
            it.pixelWidth = 600; it.pixelHeight = 600; it.byteSize = 245_000
            if let thumbData = swatch(c, s).pngData() {
                let thumbName = "snapshot-\(it.id.uuidString).png"
                let thumbURL = ClipboardStore.shared.baseDir.appendingPathComponent("Thumbs").appendingPathComponent(thumbName)
                try? thumbData.write(to: thumbURL)
                it.thumbName = thumbName
            }
            items.append(it)
        }
        for name in ["Laporan Keuangan.pdf", "Proposal.docx", "data.xlsx"] {
            let url = tmp.appendingPathComponent(name)
            FileManager.default.createFile(atPath: url.path, contents: Data(repeating: 0, count: 52_000))
            var it = ClipboardItem(kind: .file, path: url.path, sourceApp: "Finder")
            it.byteSize = 52_000
            items.append(it)
        }
        ClipboardStore.shared.items = items

        var info = NowPlayingInfo()
        info.title = "Lagu Contoh yang Cukup Panjang"
        info.artist = "Penyanyi"
        info.album = "Album 2026"
        info.duration = 214
        info.elapsed = 47
        info.timestamp = Date()
        info.isPlaying = true
        info.bundleID = "com.apple.Music"
        info.source = .appleMusic
        info.sourceName = "Apple Music"
        info.artwork = swatch(.systemPurple, "music.note")
        NowPlayingService.shared.info = info
        var usage = DayUsage()
        let sample: [(String, String, Double, UsageCategory)] = [
            ("com.microsoft.VSCode", "Visual Studio Code", 9200, .productive), ("com.google.Chrome", "Google Chrome", 6100, .other),
            ("net.whatsapp.WhatsApp", "WhatsApp", 2400, .social), ("com.apple.Notes", "Notes", 1300, .productive),
            ("com.spotify.client", "Spotify", 900, .social)]
        for (id, name, secs, cat) in sample {
            usage.apps[id] = secs; usage.names[id] = name
            for h in 8...16 { usage.hourly[h, default: [:]][cat.rawValue, default: 0] += secs / Double(9 + (h % 3)) }
        }
        ScreenTimeTracker.shared.setPreview(usage, average: 17000)
        if ProcessInfo.processInfo.environment["SNAP_HEALTH"] != nil {
            HealthStore.shared.setPreview(HealthData(steps: 6842, moveKcal: 320, moveGoal: 500, exerciseMin: 22, exerciseGoal: 30,
                                                     standHours: 7, standGoal: 12, sleepMinutes: 412, updatedAt: "2026-12-05T08:00:00+07:00"))
        }
        LyricsService.shared.lines = [
            "Baris lirik pertama di sini", "Baris kedua mulai terdengar", "Ini baris yang sedang dinyanyikan sekarang",
            "Lalu baris berikutnya datang", "Dan satu baris lagi", "Penutup bait pertama",
        ].enumerated().map { LyricLine(id: $0.offset, time: Double(20 + $0.offset * 12), text: $0.element) }
    }
}
