import AppKit
import SwiftUI

enum PomodoroPhase: String {
    case focus, shortBreak, longBreak

    var title: String {
        switch self {
        case .focus: return tr("Fokus", "Focus")
        case .shortBreak: return tr("Istirahat singkat", "Short break")
        case .longBreak: return tr("Istirahat panjang", "Long break")
        }
    }

    var color: Color {
        switch self {
        case .focus: return Theme.orange
        case .shortBreak: return Theme.spotify
        case .longBreak: return Theme.accent
        }
    }
}

/// Built-in Pomodoro timer; drives the collapsed live activity.
final class PomodoroTimer: ObservableObject {
    static let shared = PomodoroTimer()

    @Published private(set) var phase: PomodoroPhase = .focus
    @Published private(set) var isRunning = false
    @Published private(set) var remaining: TimeInterval
    @Published private(set) var sessionsToday: Int
    @Published var target: String {
        didSet { UserDefaults.standard.set(target, forKey: "pomodoroTarget") }
    }

    private var endDate: Date?
    private var timer: Timer?
    private var sessionsSinceLong = 0

    private init() {
        remaining = TimeInterval(AppSettings.shared.pomodoroFocus * 60)
        target = UserDefaults.standard.string(forKey: "pomodoroTarget") ?? ""
        let d = UserDefaults.standard
        if d.string(forKey: "pomodoroDay") == Self.dayKey() {
            sessionsToday = d.integer(forKey: "pomodoroSessions")
        } else {
            sessionsToday = 0
        }
    }

    static func dayKey(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    func duration(of phase: PomodoroPhase) -> TimeInterval {
        let s = AppSettings.shared
        switch phase {
        case .focus: return TimeInterval(s.pomodoroFocus * 60)
        case .shortBreak: return TimeInterval(s.pomodoroShort * 60)
        case .longBreak: return TimeInterval(s.pomodoroLong * 60)
        }
    }

    var progress: Double {
        let total = duration(of: phase)
        return total > 0 ? 1 - remaining / total : 0
    }

    var timeText: String {
        let s = Int(remaining.rounded(.up))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    /// Visible in the collapsed notch while running or paused mid-phase.
    var isActive: Bool { isRunning || remaining < duration(of: phase) - 0.5 }

    func toggle() { isRunning ? pause() : start() }

    func start() {
        guard !isRunning else { return }
        if remaining <= 0 { remaining = duration(of: phase) }
        endDate = Date().addingTimeInterval(remaining)
        isRunning = true
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer!, forMode: .common)
        NotchController.shared.refreshLiveActivity()
    }

    func pause() {
        tick()
        isRunning = false
        timer?.invalidate()
        endDate = nil
        NotchController.shared.refreshLiveActivity()
    }

    func reset() {
        pause()
        remaining = duration(of: phase)
        NotchController.shared.refreshLiveActivity()
    }

    func select(_ p: PomodoroPhase) {
        pause()
        phase = p
        remaining = duration(of: p)
        NotchController.shared.refreshLiveActivity()
    }

    /// Change the focus length (preset chips).
    func setFocusMinutes(_ m: Int) {
        AppSettings.shared.pomodoroFocus = m
        if phase == .focus && !isRunning { remaining = duration(of: .focus) }
    }

    func skip() { finishPhase(notify: false) }

    private func tick() {
        // New day while the app keeps running: start the session count from zero.
        if sessionsToday > 0, UserDefaults.standard.string(forKey: "pomodoroDay") != Self.dayKey() { sessionsToday = 0 }
        guard isRunning, let end = endDate else { return }
        remaining = max(0, end.timeIntervalSinceNow)
        if remaining <= 0 { finishPhase(notify: true) }
    }

    private func finishPhase(notify: Bool) {
        let wasRunning = isRunning
        timer?.invalidate()
        isRunning = false
        endDate = nil
        let finished = phase
        if finished == .focus {
            // Only a focus block that ran to the end counts; "lewati" does not.
            guard notify else {
                _ = wasRunning
                phase = .shortBreak
                remaining = duration(of: phase)
                NotchController.shared.refreshLiveActivity()
                return
            }
            recordSession()
            sessionsSinceLong += 1
            phase = sessionsSinceLong >= 4 ? .longBreak : .shortBreak
            if phase == .longBreak { sessionsSinceLong = 0 }
        } else {
            phase = .focus
        }
        remaining = duration(of: phase)
        if notify {
            NSSound(named: "Glass")?.play()
            let msg = finished == .focus
                ? tr("Fokus selesai · waktunya \(phase.title.lowercased())", "Focus done · time for a \(phase.title.lowercased())")
                : tr("Istirahat selesai · ayo fokus lagi", "Break over · back to focus")
            NotchController.shared.showToast(msg, icon: "timer")
            // Breaks start automatically; focus waits for the user.
            if phase != .focus { start() }
        }
        NotchController.shared.refreshLiveActivity()
    }

    private func recordSession() {
        let d = UserDefaults.standard
        if d.string(forKey: "pomodoroDay") != Self.dayKey() { sessionsToday = 0 }
        sessionsToday += 1
        d.set(Self.dayKey(), forKey: "pomodoroDay")
        d.set(sessionsToday, forKey: "pomodoroSessions")
        // Per-day history (minutes of finished focus), kept for 60 days.
        var h = history
        h[Self.dayKey(), default: 0] += Int(duration(of: .focus) / 60)
        let cutoff = Self.dayKey(Calendar.current.date(byAdding: .day, value: -60, to: Date())!)
        h = h.filter { $0.key >= cutoff }
        d.set(h, forKey: "pomodoroHistory")
        history = h
    }

    /// Focus minutes per day ("yyyy-MM-dd" → minutes).
    @Published private(set) var history: [String: Int] = UserDefaults.standard.dictionary(forKey: "pomodoroHistory") as? [String: Int] ?? [:]

    /// The last 7 days, oldest first: (day, minutes).
    var lastWeek: [(Date, Int)] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return (0..<7).reversed().map { back in
            let day = cal.date(byAdding: .day, value: -back, to: today)!
            return (day, history[Self.dayKey(day)] ?? 0)
        }
    }
}

struct PomodoroView: View {
    @EnvironmentObject var settings: AppSettings
    @ObservedObject var timer = PomodoroTimer.shared

    var body: some View {
        HStack(spacing: 14) {
            // Ring
            Card(padding: 16) {
                HStack(spacing: 22) {
                    ZStack {
                        RingView(progress: timer.progress, color: timer.phase.color, lineWidth: 12)
                        VStack(spacing: 2) {
                            Text(timer.timeText)
                                .font(.system(size: 34, weight: .bold).monospacedDigit())
                                .foregroundStyle(.white)
                            Text(timer.phase.title)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(timer.phase.color)
                        }
                    }
                    .frame(width: 168, height: 168)

                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 6) {
                            ForEach([PomodoroPhase.focus, .shortBreak, .longBreak], id: \.rawValue) { p in
                                Button(p.title) { timer.select(p) }
                                    .buttonStyle(PillButtonStyle(fill: timer.phase == p ? p.color.opacity(0.25) : Theme.cardRaised,
                                                                 foreground: timer.phase == p ? p.color : Theme.secondary))
                            }
                        }
                        HStack(spacing: 12) {
                            Button { timer.reset() } label: { circleIcon("arrow.counterclockwise", size: 44, fill: Theme.cardRaised) }
                                .buttonStyle(.plain)
                            Button { timer.toggle() } label: {
                                Image(systemName: timer.isRunning ? "pause.fill" : "play.fill")
                                    .font(.system(size: 22, weight: .bold))
                                    .foregroundStyle(.black)
                                    .frame(width: 60, height: 60)
                                    .background(Circle().fill(timer.phase.color))
                            }
                            .buttonStyle(.plain)
                            Button { timer.skip() } label: { circleIcon("forward.end.fill", size: 44, fill: Theme.cardRaised) }
                                .buttonStyle(.plain)
                        }
                        Text(tr("⌃⌥P mulai / jeda dari mana saja", "⌃⌥P start / pause from anywhere"))
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.tertiary)
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(width: 560)

            // Target, presets, sessions
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(text: tr("Target fokus", "Focus target"))
                    TextField(tr("Sedang mengerjakan apa?", "What are you working on?"), text: $timer.target)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.field))
                    SectionLabel(text: tr("Durasi fokus", "Focus length"))
                    HStack(spacing: 6) {
                        ForEach([15, 25, 45, 60], id: \.self) { m in
                            Button("\(m) \(tr("mnt", "min"))") { timer.setFocusMinutes(m) }
                                .buttonStyle(PillButtonStyle(fill: settings.pomodoroFocus == m ? Theme.orange.opacity(0.25) : Theme.cardRaised,
                                                             foreground: settings.pomodoroFocus == m ? Theme.orange : Theme.secondary))
                        }
                        Stepper("", value: $settings.pomodoroFocus, in: 5...120, step: 5)
                            .labelsHidden()
                            .onChange(of: settings.pomodoroFocus) { _, _ in timer.setFocusMinutes(settings.pomodoroFocus) }
                    }
                    HStack(alignment: .bottom, spacing: 16) {
                        VStack(alignment: .leading, spacing: 6) {
                            SectionLabel(text: tr("Sesi hari ini", "Sessions today"))
                            HStack(spacing: 6) {
                                ForEach(0..<max(4, min(timer.sessionsToday, 8)), id: \.self) { i in
                                    Circle()
                                        .fill(i < timer.sessionsToday ? Theme.orange : Color.white.opacity(0.12))
                                        .frame(width: 11, height: 11)
                                }
                            }
                            Text("\(timer.sessionsToday) · \(timer.history[PomodoroTimer.dayKey()] ?? 0) \(tr("mnt fokus", "min focused"))")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.secondary)
                        }
                        Spacer(minLength: 0)
                        weekChart
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 16)
    }

    /// Focus minutes for the last 7 days.
    private var weekChart: some View {
        let week = timer.lastWeek
        let maxM = max(week.map(\.1).max() ?? 0, 25)
        let total = week.map(\.1).reduce(0, +)
        return VStack(alignment: .trailing, spacing: 4) {
            Text(tr("7 hari · \(durationText(Double(total) * 60))", "7 days · \(durationText(Double(total) * 60))"))
                .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.secondary)
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(week, id: \.0) { day, m in
                    let isToday = Calendar.current.isDateInToday(day)
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(isToday ? Theme.orange : Theme.orange.opacity(0.45))
                            .frame(width: 14, height: max(3, 38 * CGFloat(m) / CGFloat(maxM)))
                            .help("\(day.formatted("EEEdMMM")): \(m) \(tr("mnt", "min"))")
                        Text(day.formatted("EEEEE")).font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(isToday ? Theme.orange : Theme.tertiary)
                    }
                }
            }
            .frame(height: 52, alignment: .bottom)
        }
    }

    private func circleIcon(_ name: String, size: CGFloat, fill: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(fill))
    }
}
