import AppKit
import SwiftUI

enum UsageCategory: String, Codable, CaseIterable {
    case productive, social, other

    var title: String {
        switch self {
        case .productive: return tr("Produktivitas", "Productivity")
        case .social: return tr("Sosial & Hiburan", "Social & Entertainment")
        case .other: return tr("Lainnya", "Other")
        }
    }

    var color: Color {
        switch self {
        case .productive: return Theme.accent
        case .social: return Color(red: 1, green: 0.37, blue: 0.6)
        case .other: return Color(red: 0.4, green: 0.85, blue: 0.85)
        }
    }
}

struct DayUsage: Codable {
    var apps: [String: Double] = [:]          // bundle id -> seconds
    var names: [String: String] = [:]         // bundle id -> display name
    var hourly: [Int: [String: Double]] = [:] // hour -> category -> seconds

    var total: Double { apps.values.reduce(0, +) }
}

/// NotchHub's own screen-time tracker: counts the frontmost app every few seconds while the
/// user is active (no input for 2 minutes = idle; screen locked/asleep = not counted).
final class ScreenTimeTracker: ObservableObject {
    static let shared = ScreenTimeTracker()

    @Published private(set) var today = DayUsage()
    @Published private(set) var weekAverage: Double = 0

    private let dir: URL
    private var dayKey = PomodoroTimer.dayKey()
    private var timer: Timer?
    private var locked = false
    private var lastSave = Date()
    private var categoryCache: [String: UsageCategory] = [:]
    private let interval: TimeInterval = 5

    private init() {
        dir = ClipboardStore.shared.baseDir.appendingPathComponent("ScreenTime", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        today = load(dayKey) ?? DayUsage()
        computeAverage()
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.locked = true }
        dnc.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.locked = false }
        let wnc = NSWorkspace.shared.notificationCenter
        wnc.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.locked = true }
        wnc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.locked = false }
        wnc.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) { [weak self] _ in self?.save() }
    }

    private func tick() {
        let key = PomodoroTimer.dayKey()
        if key != dayKey {
            save()
            dayKey = key
            today = DayUsage()
            computeAverage()
        }
        guard !locked else { return }
        let anyInput = CGEventType(rawValue: ~0)!
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        guard idle < 120 else { return }
        guard let app = NSWorkspace.shared.frontmostApplication, let id = app.bundleIdentifier else { return }
        if id == "com.apple.loginwindow" || id == "com.apple.ScreenSaver.Engine" { return }
        today.apps[id, default: 0] += interval
        if today.names[id] == nil { today.names[id] = app.localizedName ?? id }
        let hour = Calendar.current.component(.hour, from: Date())
        today.hourly[hour, default: [:]][category(for: app).rawValue, default: 0] += interval
        if Date().timeIntervalSince(lastSave) > 60 { save() }
    }

    func category(for app: NSRunningApplication) -> UsageCategory {
        category(bundleID: app.bundleIdentifier ?? "", url: app.bundleURL)
    }

    func category(bundleID: String, url: URL? = nil) -> UsageCategory {
        if let c = categoryCache[bundleID] { return c }
        let appURL = url ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        let type = appURL.flatMap { Bundle(url: $0)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String } ?? ""
        let c: UsageCategory
        let social = ["social-networking", "entertainment", "games", "music", "video", "sports", "photography", "lifestyle", "news"]
        let productive = ["productivity", "developer-tools", "business", "education", "graphics-design", "finance", "reference", "utilities", "medical"]
        if social.contains(where: { type.contains($0) }) {
            c = .social
        } else if productive.contains(where: { type.contains($0) }) {
            c = .productive
        } else {
            let lower = bundleID.lowercased()
            if ["whatsapp", "telegram", "discord", "spotify", "music", "tv", "youtube", "netflix", "instagram"].contains(where: lower.contains) {
                c = .social
            } else if ["xcode", "vscode", "code", "terminal", "word", "excel", "powerpoint", "pages", "numbers", "keynote", "notion", "notes", "claude"].contains(where: lower.contains) {
                c = .productive
            } else {
                c = .other
            }
        }
        categoryCache[bundleID] = c
        return c
    }

    var topApps: [(id: String, name: String, seconds: Double)] {
        today.apps.sorted { $0.value > $1.value }.prefix(6).map { ($0.key, today.names[$0.key] ?? $0.key, $0.value) }
    }

    func categoryTotals() -> [UsageCategory: Double] {
        var out: [UsageCategory: Double] = [:]
        for (_, cats) in today.hourly {
            for (k, v) in cats { out[UsageCategory(rawValue: k) ?? .other, default: 0] += v }
        }
        return out
    }

    func save() {
        lastSave = Date()
        let snapshot = today
        let url = dir.appendingPathComponent("\(dayKey).json")
        DispatchQueue.global(qos: .utility).async {
            if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: url, options: .atomic) }
        }
    }

    private func load(_ key: String) -> DayUsage? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("\(key).json")) else { return nil }
        return try? JSONDecoder().decode(DayUsage.self, from: data)
    }

    private func computeAverage() {
        var totals: [Double] = []
        for i in 1...7 {
            guard let d = Calendar.current.date(byAdding: .day, value: -i, to: Date()),
                  let u = load(PomodoroTimer.dayKey(d)) else { continue }
            totals.append(u.total)
        }
        weekAverage = totals.isEmpty ? 0 : totals.reduce(0, +) / Double(totals.count)
    }

    /// Snapshot helper.
    func setPreview(_ usage: DayUsage, average: Double) {
        today = usage
        weekAverage = average
    }
}

func durationText(_ seconds: Double) -> String {
    let m = Int(seconds / 60)
    if m >= 60 { return tr("\(m / 60) j \(m % 60) m", "\(m / 60)h \(m % 60)m") }
    return tr("\(m) m", "\(m)m")
}

struct ScreenTimeView: View {
    @ObservedObject var tracker = ScreenTimeTracker.shared

    var body: some View {
        HStack(spacing: 14) {
            chartCard.frame(width: 560)
            appsCard
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 16)
    }

    private var chartCard: some View {
        let total = tracker.today.total
        let avg = tracker.weekAverage
        let maxHour = max(600, (0..<24).map { h in tracker.today.hourly[h]?.values.reduce(0, +) ?? 0 }.max() ?? 0)
        let totals = tracker.categoryTotals()
        return Card(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 0) {
                        SectionLabel(text: tr("Hari ini", "Today"))
                        Text(durationText(total)).font(.system(size: 28, weight: .bold)).foregroundStyle(.white)
                    }
                    Spacer()
                    if avg > 0 {
                        let diff = (total - avg) / avg
                        Label(tr("\(Int(abs(diff) * 100))% \(diff >= 0 ? "di atas" : "di bawah") rata-rata 7 hari",
                                 "\(Int(abs(diff) * 100))% \(diff >= 0 ? "above" : "below") 7-day average"),
                              systemImage: diff >= 0 ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                            .font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.secondary)
                    } else {
                        Text(tr("Rata-rata 7 hari muncul setelah beberapa hari", "7-day average appears after a few days"))
                            .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
                    }
                }
                // Hourly stacked bars
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(0..<24, id: \.self) { h in
                        let cats = tracker.today.hourly[h] ?? [:]
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            ForEach([UsageCategory.other, .social, .productive], id: \.self) { c in
                                let v = cats[c.rawValue] ?? 0
                                if v > 0 {
                                    Rectangle().fill(c.color).frame(height: max(1, CGFloat(v / maxHour) * 120))
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 120)
                        .background(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.05)).frame(height: 120) }
                        .clipShape(RoundedRectangle(cornerRadius: 2))
                    }
                }
                HStack {
                    ForEach([0, 6, 12, 18], id: \.self) { h in
                        Text(String(format: "%02d.00", h)).font(.system(size: 9.5)).foregroundStyle(Theme.tertiary)
                        if h != 18 { Spacer() }
                    }
                    Spacer()
                }
                HStack(spacing: 14) {
                    ForEach(UsageCategory.allCases, id: \.self) { c in
                        HStack(spacing: 5) {
                            Circle().fill(c.color).frame(width: 7, height: 7)
                            Text("\(c.title) \(durationText(totals[c] ?? 0))")
                                .font(.system(size: 11)).foregroundStyle(Theme.secondary)
                        }
                    }
                }
            }
        }
    }

    private var appsCard: some View {
        let top = tracker.topApps
        let maxV = top.first?.seconds ?? 1
        return Card(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: tr("Paling sering dipakai", "Most used"))
                if top.isEmpty {
                    Text(tr("Data akan muncul setelah beberapa menit memakai Mac.", "Data appears after a few minutes of use."))
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ForEach(top, id: \.id) { app in
                        HStack(spacing: 10) {
                            Image(nsImage: icon(app.id)).resizable().frame(width: 24, height: 24)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(app.name).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                                    Spacer()
                                    Text(durationText(app.seconds)).font(.system(size: 11.5).monospacedDigit()).foregroundStyle(Theme.secondary)
                                }
                                BarProgress(progress: app.seconds / maxV,
                                            color: tracker.category(bundleID: app.id).color, height: 5)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func icon(_ id: String) -> NSImage {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSWorkspace.shared.icon(for: .application)
    }
}
