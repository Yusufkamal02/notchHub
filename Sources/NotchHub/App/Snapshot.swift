import EventKit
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
        AppDelegate.registerHotKeys()   // real entries for the Pintasan module
        EventKitService.forceGranted = true
        if ProcessInfo.processInfo.environment["SNAP_LONG"] != nil { seedLongEventKit() }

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
        // EventKit's own async fetch (no access from a shell) may have cleared the sample data.
        if ProcessInfo.processInfo.environment["SNAP_LONG"] != nil { seedLongEventKit() }
        let only = ProcessInfo.processInfo.environment["SNAP_ONLY"]
        for m in Module.allCases where m != .rak && m != .media && (only == nil || only == m.rawValue) {
            render("m-\(m.rawValue)") { model.module = m }
        }
        // Editors (details of a reminder, new event).
        var rd = ReminderDraft()
        rd.title = "Rapat tim mingguan"; rd.notes = "Bawa laporan Q4"; rd.hasDate = true; rd.hasTime = true
        rd.repeatRule = .weekly; rd.priority = .medium
        render("e-reminder-editor") { model.module = .tasks; TasksUIState.shared.draft = rd }
        render("e-event-editor") { TasksUIState.shared.draft = nil; model.module = .calendar
            var ed = EventDraft(day: Date()); ed.title = "Presentasi klien"; ed.location = "Ruang 3"; CalendarUIState.shared.draft = ed }
        TasksUIState.shared.draft = nil; CalendarUIState.shared.draft = nil
        render("e-tasks-quickadd") { model.module = .tasks }
        // Overflow check: lay every state out at the panel size and report anything that
        // asks for more room than it is given.
        var overflow = 0
        func measure<V: View>(_ name: String, _ view: V, _ size: CGSize) {
            let host = NSHostingController(rootView: view
                .environmentObject(model).environmentObject(AppSettings.shared).environmentObject(ClipboardStore.shared)
                .environmentObject(NowPlayingService.shared).environmentObject(LyricsService.shared))
            let fit = host.sizeThatFits(in: size)
            let bad = fit.width > size.width + 0.5 || fit.height > size.height + 0.5
            if bad { overflow += 1 }
            print("\(bad ? "OVERFLOW" : "ok      ") \(name): needs \(Int(fit.width))×\(Int(fit.height)) of \(Int(size.width))×\(Int(size.height))")
        }
        model.mode = .expanded
        for m in Module.allCases {
            model.module = m
            let content = CGSize(width: NotchModel.expandedWidth, height: model.contentHeight(for: m))
            measure("module \(m.rawValue)", ModuleContent(module: m), content)
            measure("header \(m.rawValue)", HeaderView().padding(.horizontal, 28), CGSize(width: NotchModel.expandedWidth, height: 60))
        }
        TasksUIState.shared.draft = rd
        CalendarUIState.shared.draft = EventDraft(day: Date())
        for m in [Module.tasks, .calendar] {
            model.module = m
            measure("editor \(m.rawValue)", ModuleContent(module: m), CGSize(width: NotchModel.expandedWidth, height: model.contentHeight(for: m)))
        }
        model.mode = .collapsed; model.liveActivity = true
        measure("collapsed", CollapsedView(), model.currentSize)
        model.mode = .toast
        measure("toast", ToastView(), model.currentSize)
        print("overflow count: \(overflow)")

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
        info.title = "Lagu Contoh yang Cukup Panjang Sekali Sampai Tidak Muat di Satu Baris Kartu"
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

    /// Long real-world titles (unsaved objects, nothing touches the user's data).
    private static func seedLongEventKit() {
        let ek = EventKitService.shared
        let cal = EKCalendar(for: .event, eventStore: ek.store)
        cal.title = "Kerja"; cal.color = .systemBlue
        let ev = EKEvent(eventStore: ek.store)
        ev.calendar = cal
        ev.title = "Webinar sedang berlangsung! Login sekarang untuk mengikuti sesi tanya jawab bersama pembicara"
        ev.startDate = Date().addingTimeInterval(-600); ev.endDate = Date().addingTimeInterval(3000)
        ek.events = [ev]
        let rcal = EKCalendar(for: .reminder, eventStore: ek.store)
        rcal.title = "Pengingat"; rcal.color = .systemOrange
        let r = EKReminder(eventStore: ek.store)
        r.calendar = rcal
        r.title = "Membuat Konten Animasi 3D Electrical Engineering untuk presentasi akhir semester dan portofolio"
        var due = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        due.calendar = Calendar.current
        r.dueDateComponents = due
        ek.reminders = [r]
        var w = WeatherNow()
        w.place = "Kabupaten Sukoharjo, Jawa Tengah"; w.temp = 32; w.feels = 36; w.humidity = 70; w.code = 1
        w.high = 33; w.low = 24; w.uv = 7; w.rainChance = 20
        w.hours = (0..<10).map { HourForecast(id: $0, time: Date().addingTimeInterval(Double($0) * 3600), temp: 30, code: 1, isDay: true, rain: 10) }
        WeatherService.shared.now = w
    }
}
