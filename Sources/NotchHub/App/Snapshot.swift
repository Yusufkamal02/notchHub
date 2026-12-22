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
        // Renders flip saved settings (week mode); put the user's values back on exit.
        let savedWeekMode = CalendarUIState.shared.weekMode
        atexit_b { CalendarUIState.shared.weekMode = savedWeekMode; UserDefaults.standard.synchronize() }
        if ProcessInfo.processInfo.environment["SNAP_LONG"] != nil { seedLongEventKit() }

        let model = NotchController.shared.model
        model.notchSize = CGSize(width: 185, height: 32)
        model.hasNotch = true

        func render(_ name: String, _ configure: () -> Void) {
            configure()
            var size = model.currentSize
            if model.mode == .expanded { size.height += NotchModel.dockGap + NotchModel.dockHeight + 8 }
            let env = ProcessInfo.processInfo.environment
            let backdrop: AnyView = env["SNAP_WALL"] != nil
                ? AnyView(LinearGradient(colors: [Color(red: 0.16, green: 0.2, blue: 0.3), Color(red: 0.55, green: 0.42, blue: 0.32)],
                                         startPoint: .top, endPoint: .bottom))
                : AnyView(env["SNAP_README"] != nil ? Color.clear : Color(white: 0.75))
            let root = NotchRootView()
                .environmentObject(model)
                .environmentObject(AppSettings.shared)
                .environmentObject(ClipboardStore.shared)
                .environmentObject(NowPlayingService.shared)
                .environmentObject(LyricsService.shared)
                .frame(width: size.width + 40, height: size.height + 20)
                .background(backdrop)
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

        if ProcessInfo.processInfo.environment["SNAP_README"] != nil {
            readmeData()
            let savedTarget = PomodoroTimer.shared.target
            PomodoroTimer.shared.target = "Menulis laporan Q4"
            render("dashboard") { model.mode = .expanded; model.module = .dashboard }
            render("rak") { model.module = .rak }
            render("media") { model.module = .media }
            render("calendar-week") { model.module = .calendar; CalendarUIState.shared.weekMode = true }
            render("calendar-editor") { CalendarUIState.shared.weekMode = false
                var d = EventDraft(day: Date()); d.title = "Presentasi klien"; d.location = "https://zoom.us/j/123456789"
                d.repeatRule = .weekly; CalendarUIState.shared.draft = d }
            CalendarUIState.shared.draft = nil
            render("tasks") { model.module = .tasks }
            render("tasks-editor") {
                var d = ReminderDraft(); d.title = "Rapat tim mingguan"; d.notes = "Bawa laporan Q4"
                d.hasDate = true; d.hasTime = true; d.repeatRule = .weekly; d.priority = .medium
                TasksUIState.shared.draft = d }
            TasksUIState.shared.draft = nil
            render("pomodoro") { model.module = .pomodoro }
            render("weather") { model.module = .weather }
            render("screentime") { model.module = .screentime }
            PomodoroTimer.shared.target = savedTarget
            exit(0)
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
        render("e-calendar-week") {
            let ek = EventKitService.shared
            let cal = EKCalendar(for: .event, eventStore: ek.store); cal.title = "Kerja"; cal.color = .systemBlue
            let home = EKCalendar(for: .event, eventStore: ek.store); home.title = "Pribadi"; home.color = .systemOrange
            let c = Calendar.current
            let samples: [(Int, Int, String, EKCalendar, String?)] = [
                (0, 9, "Standup tim", cal, "https://us02web.zoom.us/j/123456789"),
                (0, 14, "Review desain", cal, "https://meet.google.com/abc-defg-hij"),
                (1, 10, "Presentasi klien", cal, nil), (2, 19, "Makan malam keluarga", home, nil),
                (3, 13, "Sync mingguan", cal, "https://teams.microsoft.com/l/meetup-join/19%3a"),
                (4, 8, "Gym", home, nil), (-1, 15, "Wawancara", cal, "https://zoom.us/j/987654321")]
            ek.events = samples.map { off, h, t, k, link in
                let e = EKEvent(eventStore: ek.store); e.calendar = k; e.title = t
                let d = c.date(byAdding: .day, value: off, to: c.startOfDay(for: Date()))!
                e.startDate = c.date(bySettingHour: h, minute: 0, second: 0, of: d)!; e.endDate = e.startDate.addingTimeInterval(3600)
                if let link { e.url = URL(string: link) }
                return e
            }
            model.module = .calendar; CalendarUIState.shared.weekMode = true
        }
        render("e-calendar-agenda-join") { CalendarUIState.shared.weekMode = false; CalendarUIState.shared.draft = nil }
        render("e-dashboard-join") { model.module = .dashboard }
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
        let now = Date()
        NotesService.shared.setPreview([
            NoteItem(id: "n1", title: "Ide konten minggu ini", modified: now.addingTimeInterval(-600),
                     body: "Ide konten minggu ini\nVideo tips produktivitas pakai NotchHub\nCarousel: 5 kebiasaan pagi\n\nDeadline: Jumat"),
            NoteItem(id: "n2", title: "Belanja bulanan", modified: now.addingTimeInterval(-86400),
                     body: "Belanja bulanan\nBeras 5 kg\nTelur\nKopi"),
            NoteItem(id: "n3", title: "Foto struk kantor", modified: now.addingTimeInterval(-3 * 86400),
                     body: "Foto struk kantor\nLihat lampiran", attachments: 2),
        ])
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

    /// Sample data for the README screenshots (unsaved objects; nothing touches real data).
    private static func readmeData() {
        let ek = EventKitService.shared
        let work = EKCalendar(for: .event, eventStore: ek.store); work.title = "Kerja"; work.color = .systemBlue
        let home = EKCalendar(for: .event, eventStore: ek.store); home.title = "Pribadi"; home.color = .systemOrange
        let c = Calendar.current
        let today = c.startOfDay(for: Date())
        let samples: [(Int, Int, String, EKCalendar, String?)] = [
            (0, 9, "Standup tim", work, "https://zoom.us/j/123456789"), (0, 13, "Review desain", work, "https://meet.google.com/abc-defg-hij"),
            (0, 23, "Baca buku", home, nil), (1, 10, "Presentasi klien", work, nil), (2, 19, "Makan malam keluarga", home, nil),
            (3, 13, "Sync mingguan", work, "https://teams.microsoft.com/l/meetup-join/x"), (4, 7, "Gym", home, nil),
            (-1, 15, "Wawancara kandidat", work, nil), (-2, 11, "Belanja bulanan", home, nil)]
        ek.events = samples.map { off, h, t, k, link in
            let e = EKEvent(eventStore: ek.store); e.calendar = k; e.title = t
            let d = c.date(byAdding: .day, value: off, to: today)!
            e.startDate = c.date(bySettingHour: h, minute: 0, second: 0, of: d)!; e.endDate = e.startDate.addingTimeInterval(3600)
            if let link { e.url = URL(string: link) }
            return e
        }.sorted { $0.startDate < $1.startDate }
        let list = EKCalendar(for: .reminder, eventStore: ek.store); list.title = "Pengingat"; list.color = .systemOrange
        // (title, days from today or nil = no date, hour, priority)
        let rTitles: [(String, Int?, Int?, Int)] = [("Kirim laporan Q4", 0, 15, 1), ("Bayar tagihan listrik", -1, nil, 0),
                                                     ("Telepon ibu", 0, 19, 0), ("Presentasi klien", 2, 10, 5),
                                                     ("Beli kopi", nil, nil, 0), ("Perpanjang SIM", 9, nil, 0)]
        ek.reminders = rTitles.map { t, day, h, prio in
            let r = EKReminder(eventStore: ek.store); r.calendar = list; r.title = t; r.priority = prio
            if let day {
                var due = c.dateComponents([.year, .month, .day], from: c.date(byAdding: .day, value: day, to: Date())!); due.calendar = c
                if let h { due.hour = h; due.minute = 0 }
                r.dueDateComponents = due
            }
            return r
        }
        var w = WeatherNow()
        w.place = "Jakarta"; w.temp = 31; w.feels = 35; w.humidity = 68; w.code = 2; w.isDay = true
        w.high = 33; w.low = 25; w.uv = 8; w.rainChance = 30
        w.hours = (0..<10).map { HourForecast(id: $0, time: Date().addingTimeInterval(Double($0) * 3600), temp: 31 - Double($0) / 2,
                                              code: $0 > 5 ? 61 : 2, isDay: $0 < 4, rain: $0 > 5 ? 60 : 10) }
        WeatherService.shared.now = w
        HealthStore.shared.setPreview(HealthData(steps: 6842, moveKcal: 320, moveGoal: 500, exerciseMin: 22, exerciseGoal: 30,
                                                 standHours: 7, standGoal: 12, sleepMinutes: 412, updatedAt: "2026-12-05T08:00:00+07:00"))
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
