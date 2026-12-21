import EventKit
import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var player: NowPlayingService
    @ObservedObject var ek = EventKitService.shared
    @ObservedObject var pomodoro = PomodoroTimer.shared
    @ObservedObject var weather = WeatherService.shared
    @ObservedObject var health = HealthStore.shared
    @ObservedObject var screen = ScreenTimeTracker.shared

    var body: some View {
        // No cards: four columns split by hairlines, two rows split by one rule, like a
        // control-centre sheet. Column widths are fixed so a long title can't widen one.
        let col = (NotchModel.expandedWidth - 40 - 3) / 4   // 3 hairline dividers
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                cell(.calendar, width: col, header: false) { eventsCell }
                divider
                cell(.tasks, width: col, header: false) { tasksCell }
                divider
                cell(.weather, width: col, header: false) { weatherCell }
                divider
                cell(.dayprogress, width: col) { dayCell }
            }
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1).padding(.horizontal, 14)
            HStack(spacing: 0) {
                cell(.media, width: col) { mediaCell }
                divider
                cell(.health, width: col) { healthCell }
                divider
                cell(.screentime, width: col) { screenCell }
                divider
                cell(.pomodoro, width: col) { pomodoroCell }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 2)
        .padding(.bottom, 14)
        .onAppear { health.reload() }
    }

    private var divider: some View {
        Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1).padding(.vertical, 14)
    }

    private func cell<C: View>(_ m: Module, width: CGFloat, header: Bool = true, @ViewBuilder _ content: () -> C) -> some View {
        DashCell(module: m, header: header, content: content())
            .frame(width: width)
            .frame(maxHeight: .infinity)
    }

    // MARK: Row 1

    @ViewBuilder private var eventsCell: some View {
        if !ek.hasEvents {
            hint(tr("Ketuk untuk mengizinkan Kalender", "Tap to allow Calendar"))
        } else {
            let now = Date()
            let cal = Calendar.current
            let both = (ek.events(on: now) + ek.events(on: cal.date(byAdding: .day, value: 1, to: now)!))
                .filter { $0.endDate > now && !$0.isAllDay }
            // An event that runs past midnight is listed on both days: keep it once.
            var seen = Set<String>()
            let soon = both.filter { seen.insert("\($0.eventIdentifier ?? "")|\($0.startDate.timeIntervalSince1970)").inserted }
            if soon.isEmpty {
                big(tr("Kosong", "Free"), tr("Tidak ada acara lagi hari ini", "Nothing else today"))
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    // By position: unsaved events and the occurrences of a repeating one share an id.
                    ForEach(Array(soon.prefix(2).enumerated()), id: \.offset) { _, ev in DashEventRow(event: ev) }
                }
            }
        }
    }

    @ViewBuilder private var tasksCell: some View {
        if ek.hasReminders {
            let open = ek.reminders
                .filter { EventKitService.isToday($0) || EventKitService.dueDate($0).map { $0 < Date() } == true || $0.priority > 0 }
                .sorted { (EventKitService.dueDate($0) ?? .distantFuture) < (EventKitService.dueDate($1) ?? .distantFuture) }
            if open.isEmpty {
                big(tr("Semua beres 🎉", "All done 🎉"), tr("\(ek.completedToday) selesai hari ini", "\(ek.completedToday) done today"))
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(open.prefix(2)), id: \.calendarItemIdentifier) { r in DashTaskRow(reminder: r) }
                    if open.count > 2 {
                        Text(tr("+\(open.count - 2) lagi", "+\(open.count - 2) more"))
                            .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
                            .padding(.leading, 30)
                    }
                }
            }
        } else {
            hint(tr("Ketuk untuk mengizinkan Pengingat", "Tap to allow Reminders"))
        }
    }

    @ViewBuilder private var weatherCell: some View {
        if let w = weather.now {
            HStack(spacing: 12) {
                Image(systemName: WeatherService.symbol(w.code, day: w.isDay))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 36))
                    .frame(width: 44)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(Int(w.temp.rounded()))°C").font(.system(size: 30, weight: .bold).monospacedDigit()).foregroundStyle(.white)
                        .lineLimit(1).fixedSize()
                    Text(w.place).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text(WeatherService.text(w.code)).font(.system(size: 11.5)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 7) {
                    stat("umbrella.fill", "\(w.rainChance)%")
                    stat("humidity.fill", "\(w.humidity)%")
                    stat("thermometer.medium", "\(Int(w.feels.rounded()))°")
                }
            }
            .frame(maxHeight: .infinity)
        } else {
            hint(tr("Memuat cuaca…", "Loading weather…"))
        }
    }

    private func stat(_ icon: String, _ value: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(Theme.accent).frame(width: 14)
            Text(value).font(.system(size: 13, weight: .bold).monospacedDigit()).foregroundStyle(.white)
        }
    }

    private var dayCell: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            let c = Calendar.current.dateComponents([.hour, .minute], from: ctx.date)
            let m = Double(c.hour! * 60 + c.minute!)
            let s = AppSettings.shared
            let ws = Double(s.workStart), we = Double(s.workEnd)
            let p = we > ws ? min(1, max(0, (m - ws) / (we - ws))) : 0
            let left = max(0, we - m)
            let tip = DayProgressView.tips[(Int(m) / 20) % DayProgressView.tips.count]
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if m < ws {
                        Text(tr("Mulai \(clock(ws))", "Starts \(clock(ws))")).font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                    } else if left > 0 {
                        Text(span(left)).font(.system(size: 26, weight: .bold).monospacedDigit()).foregroundStyle(.white)
                        Text(tr("lagi", "left")).font(.system(size: 13)).foregroundStyle(Theme.secondary)
                    } else {
                        Text(tr("Selesai 🎉", "Done 🎉")).font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                    }
                    Spacer(minLength: 0)
                    Text("\(clock(ws)) – \(clock(we))").font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.tertiary)
                }
                BarProgress(progress: p, color: Theme.accent, height: 6)
                Text(tr(tip.0, tip.1))
                    .font(.system(size: 11.5)).italic()
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Row 2

    @ViewBuilder private var mediaCell: some View {
        let info = player.info
        if info.hasContent {
            HStack(spacing: 12) {
                Artwork(image: info.artwork, size: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text(info.title).font(.system(size: 14, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                    Text(info.artist).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
                    HStack(spacing: 16) {
                        Button { player.previous() } label: { Image(systemName: "backward.fill") }
                        Button { player.togglePlayPause() } label: {
                            Image(systemName: info.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 18))
                        }
                        Button { player.next() } label: { Image(systemName: "forward.fill") }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.top, 4)
                }
                Spacer(minLength: 0)
            }
        } else {
            big(L.t("media.nothing"), L.t("media.nothing.sub"))
        }
    }

    @ViewBuilder private var healthCell: some View {
        let d = health.data
        HStack(spacing: 12) {
            ActivityRings(move: (d?.moveKcal ?? 0) / max(1, d?.moveGoal ?? 1),
                          exercise: (d?.exerciseMin ?? 0) / max(1, d?.exerciseGoal ?? 30),
                          stand: (d?.standHours ?? 0) / max(1, d?.standGoal ?? 12), size: 62)
            VStack(alignment: .leading, spacing: 3) {
                if let steps = d?.steps {
                    Text(steps.formatted(.number.precision(.fractionLength(0)))).font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                    Text(tr("langkah", "steps")).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                } else {
                    Text(tr("Belum terhubung", "Not connected")).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                }
                Label("\(health.water)/\(health.waterGoal)", systemImage: "drop.fill")
                    .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.accent)
            }
            Spacer(minLength: 0)
        }
    }

    private var screenCell: some View {
        let t = screen.today
        let top = t.apps.max { $0.value < $1.value }
        return VStack(alignment: .leading, spacing: 6) {
            Text(span(t.total / 60)).font(.system(size: 26, weight: .bold).monospacedDigit()).foregroundStyle(.white)
            if screen.weekAverage > 0 {
                let diff = t.total - screen.weekAverage
                Label(tr("\(span(abs(diff) / 60)) \(diff >= 0 ? "di atas" : "di bawah") rata-rata",
                         "\(span(abs(diff) / 60)) \(diff >= 0 ? "above" : "below") average"),
                      systemImage: diff >= 0 ? "arrow.up.right" : "arrow.down.right")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(diff >= 0 ? Theme.orange : Color.green)
                    .lineLimit(1)
            }
            if let top {
                Text(tr("Paling lama: \(t.names[top.key] ?? top.key)", "Most used: \(t.names[top.key] ?? top.key)"))
                    .font(.system(size: 11.5)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
        }
    }

    private var pomodoroCell: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(pomodoro.timeText).font(.system(size: 28, weight: .bold).monospacedDigit()).foregroundStyle(.white)
                    Text(pomodoro.phase.title.uppercased())
                        .font(.system(size: 10, weight: .heavy)).tracking(0.6)
                        .foregroundStyle(pomodoro.phase.color)
                        .lineLimit(1)
                }
                Text(pomodoro.isRunning ? tr("Berjalan", "Running") : tr("Dijeda", "Paused"))
                    .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                HStack(spacing: 10) {
                    Button { pomodoro.reset() } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 28, height: 28).background(Circle().fill(Color.white.opacity(0.1)))
                    }
                    Button { pomodoro.toggle() } label: {
                        Image(systemName: pomodoro.isRunning ? "pause.fill" : "play.fill")
                            .font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 34, height: 34).background(Circle().fill(pomodoro.phase.color))
                    }
                    Button { pomodoro.skip() } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 28, height: 28).background(Circle().fill(Color.white.opacity(0.1)))
                    }
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
            RingView(progress: pomodoro.progress, color: pomodoro.phase.color, lineWidth: 4)
                .frame(width: 34, height: 34)
        }
    }

    private func span(_ minutes: Double) -> String {
        let m = Int(minutes.rounded())
        return m >= 60 ? (m % 60 == 0 ? "\(m / 60)\(tr("j", "h"))" : "\(m / 60)\(tr("j", "h")) \(m % 60)m") : "\(m)m"
    }

    private func clock(_ minutes: Double) -> String {
        String(format: "%d:%02d", Int(minutes) / 60, Int(minutes) % 60)
    }

    // MARK: Helpers

    private func big(_ title: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
            Text(sub).font(.system(size: 11.5)).foregroundStyle(Theme.secondary).lineLimit(2)
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(Theme.secondary)
    }

    private func eventTime(_ ev: EKEvent) -> String {
        let now = Date()
        if ev.startDate <= now { return tr("Sedang berlangsung · s/d \(ev.endDate.formatted("HHmm"))", "Now · until \(ev.endDate.formatted("HHmm"))") }
        let mins = Int(ev.startDate.timeIntervalSince(now) / 60)
        if mins < 60 { return tr("\(mins) menit lagi", "in \(mins) min") }
        let day = Calendar.current.isDateInToday(ev.startDate) ? "" : ev.startDate.formatted("EEE") + " "
        return day + ev.startDate.formatted("HHmm")
    }
}

/// A reminder due today that can be ticked off from the Dashboard (same grace period
/// as in Tugas, so an accidental tick can be undone).
struct DashboardReminderRow: View {
    let reminder: EKReminder
    @ObservedObject var ui = TasksUIState.shared

    var body: some View {
        let done = ui.pendingDone.contains(reminder.calendarItemIdentifier)
        let color = reminder.calendar.swiftColor
        HStack(spacing: 6) {
            Button { ui.toggle(reminder) } label: {
                ZStack {
                    Circle().stroke(color, lineWidth: 1.4)
                    if done { Circle().fill(color).padding(2.5) }
                }
                .frame(width: 13, height: 13)
                .padding(3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(done ? tr("Batalkan", "Undo") : tr("Tandai selesai", "Mark as done"))
            Text(reminder.title ?? "")
                .font(.system(size: 11.5))
                .foregroundStyle(done ? Theme.secondary : .white.opacity(0.9))
                .strikethrough(done, color: Theme.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
            if let due = EventKitService.dueDate(reminder), reminder.dueDateComponents?.hour != nil {
                Text(due.formatted("HHmm")).font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(due < Date() && !done ? Theme.red : Theme.tertiary)
            }
        }
        .frame(height: 17)
    }
}

// MARK: - Dashboard pieces

/// One Dashboard section: an optional small header, then the content. Clicking empty
/// space opens the module; buttons inside keep their own action.
struct DashCell<Content: View>: View {
    let module: Module
    var header = true
    let content: Content
    @Local private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if header {
                HStack(spacing: 7) {
                    Image(systemName: module.icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.secondary)
                    Text(module.title).font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.tertiary).opacity(hover ? 1 : 0)
                }
            }
            content
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: header ? .topLeading : .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(hover ? 0.04 : 0)).padding(4))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
        .onTapGesture { NotchController.shared.setModule(module) }
    }
}

/// Upcoming event: calendar tile, title, time range and a one-click join icon.
struct DashEventRow: View {
    let event: EKEvent

    var body: some View {
        let color = event.calendar.swiftColor
        HStack(spacing: 12) {
            Image(systemName: "calendar")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color.opacity(0.18)))
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title ?? "").font(.system(size: 14, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                Text(time).font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(event.startDate <= Date() ? color : Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if let (url, service) = event.meetingURL {
                Button {
                    NSWorkspace.shared.open(url)
                    NotchController.shared.collapse(restoreFocus: false)
                } label: {
                    Image(systemName: "video.fill")
                        .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(service.color))
                }
                .buttonStyle(.plain)
                .help(tr("Gabung \(service.rawValue)", "Join \(service.rawValue)"))
            }
        }
    }

    private var time: String {
        let range = "\(event.startDate.formatted("HHmm")) – \(event.endDate.formatted("HHmm"))"
        if event.startDate <= Date() { return tr("Sekarang · ", "Now · ") + range }
        return Calendar.current.isDateInToday(event.startDate) ? range : tr("Besok ", "Tomorrow ") + range
    }
}

/// Reminder with its due time and a big tick circle on the right.
struct DashTaskRow: View {
    let reminder: EKReminder
    @ObservedObject var ui = TasksUIState.shared

    var body: some View {
        let done = ui.pendingDone.contains(reminder.calendarItemIdentifier)
        let due = EventKitService.dueDate(reminder)
        let overdue = !done && (due.map { $0 < Date() && !Calendar.current.isDateInToday($0) } ?? false)
        HStack(spacing: 10) {
            Image(systemName: reminder.priority > 0 ? "exclamationmark.circle" : "checkmark.circle")
                .font(.system(size: 17)).foregroundStyle(reminder.priority > 0 ? Theme.orange : Theme.secondary)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(reminder.title ?? "").font(.system(size: 14, weight: .bold))
                    .foregroundStyle(done ? Theme.secondary : .white)
                    .strikethrough(done, color: Theme.secondary)
                    .lineLimit(1)
                Text(dueText(due)).font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(overdue ? Theme.red : Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { ui.toggle(reminder) } label: {
                ZStack {
                    Circle().stroke(done ? Theme.accent : Theme.secondary, lineWidth: 1.6)
                    if done { Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(Theme.accent) }
                }
                .frame(width: 24, height: 24)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(done ? tr("Batalkan", "Undo") : tr("Tandai selesai", "Mark as done"))
        }
    }

    private func dueText(_ due: Date?) -> String {
        guard let due else { return reminder.calendar.title }
        let cal = Calendar.current
        let hasTime = reminder.dueDateComponents?.hour != nil
        let day: String
        if cal.isDateInToday(due) { day = tr("Hari ini", "Today") }
        else if cal.isDateInTomorrow(due) { day = tr("Besok", "Tomorrow") }
        else if cal.isDateInYesterday(due) { day = tr("Kemarin", "Yesterday") }
        else { day = due.formatted("d MMM") }
        return hasTime ? "\(day), \(due.formatted("HHmm"))" : day
    }
}
