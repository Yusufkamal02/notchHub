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
        // Fixed column widths derived from the panel width: a Grid sizes its columns from
        // the cells' ideal widths, so a long event title used to push it past the panel.
        let gap: CGFloat = 10
        let col = ((NotchModel.expandedWidth - 40) - gap * 3) / 4
        VStack(spacing: gap) {
            HStack(spacing: gap) {
                widget(.calendar) { nextEvent }.frame(width: col)
                widget(.pomodoro) { pomodoroWidget }.frame(width: col)
                widget(.media) { nowPlaying }.frame(width: col * 2 + gap)
            }
            HStack(spacing: gap) {
                widget(.dayprogress) { dayProgress }.frame(width: col)
                widget(.tasks) { tasksWidget }.frame(width: col)
                widget(.health) { healthWidget }.frame(width: col)
                widget(.weather) { weatherWidget }.frame(width: col)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 16)
        .onAppear { health.reload() }
    }

    private func widget<C: View>(_ m: Module, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(m.title, systemImage: m.icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.secondary)
            content()
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(12)
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .onTapGesture { NotchController.shared.setModule(m) }
    }

    // MARK: Widgets

    @ViewBuilder private var nextEvent: some View {
        if !ek.hasEvents {
            hint(tr("Ketuk untuk mengizinkan Kalender", "Tap to allow Calendar"))
        } else if let ev = ek.nextEvent {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2).fill(ev.calendar.swiftColor).frame(width: 4, height: 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(ev.title ?? "").font(.system(size: 15, weight: .bold)).foregroundStyle(.white).lineLimit(2)
                        Text(eventTime(ev)).font(.system(size: 12, weight: .medium)).foregroundStyle(ev.calendar.swiftColor).lineLimit(1)
                    }
                }
                JoinButton(event: ev)
                Spacer(minLength: 0)
                Text(tr("\(ek.events(on: Date()).count) acara hari ini", "\(ek.events(on: Date()).count) events today"))
                    .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
            }
        } else {
            big(tr("Kosong", "Free"), tr("Tidak ada acara lagi", "No more events"))
        }
    }

    private var pomodoroWidget: some View {
        HStack(spacing: 12) {
            ZStack {
                RingView(progress: pomodoro.progress, color: pomodoro.phase.color, lineWidth: 7)
                Image(systemName: pomodoro.isRunning ? "pause.fill" : "play.fill")
                    .font(.system(size: 14, weight: .bold)).foregroundStyle(pomodoro.phase.color)
            }
            .frame(width: 58, height: 58)
            .onTapGesture { pomodoro.toggle() }
            VStack(alignment: .leading, spacing: 2) {
                Text(pomodoro.timeText).font(.system(size: 22, weight: .bold).monospacedDigit()).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(pomodoro.phase.title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(pomodoro.phase.color)
                Text(tr("\(pomodoro.sessionsToday) sesi hari ini", "\(pomodoro.sessionsToday) sessions today"))
                    .font(.system(size: 11)).foregroundStyle(Theme.tertiary).lineLimit(1)
            }
        }
    }

    @ViewBuilder private var nowPlaying: some View {
        let info = player.info
        if info.hasContent {
            HStack(spacing: 14) {
                Artwork(image: info.artwork, size: 86)
                VStack(alignment: .leading, spacing: 4) {
                    Text(info.title).font(.system(size: 16, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                    Text(info.artist).font(.system(size: 12.5)).foregroundStyle(Theme.secondary).lineLimit(1)
                    SourceChip(source: info.source, name: info.sourceName)
                    HStack(spacing: 18) {
                        Button { player.previous() } label: { Image(systemName: "backward.fill") }
                        Button { player.togglePlayPause() } label: {
                            Image(systemName: info.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 20))
                        }
                        Button { player.next() } label: { Image(systemName: "forward.fill") }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
        } else {
            big(L.t("media.nothing"), L.t("media.nothing.sub"))
        }
    }

    private var dayProgress: some View {
        TimelineView(.periodic(from: .now, by: 60)) { ctx in
            let c = Calendar.current.dateComponents([.hour, .minute], from: ctx.date)
            let m = Double(c.hour! * 60 + c.minute!)
            let s = AppSettings.shared
            let work = min(1, max(0, (m - Double(s.workStart)) / Double(max(1, s.workEnd - s.workStart))))
            VStack(alignment: .leading, spacing: 8) {
                Text("\(Int(m / 1440 * 100))%").font(.system(size: 26, weight: .bold)).foregroundStyle(.white)
                BarProgress(progress: m / 1440, color: Theme.accent, height: 6)
                Text(tr("Jam kerja \(Int(work * 100))%", "Work day \(Int(work * 100))%"))
                    .font(.system(size: 11.5)).foregroundStyle(Theme.orange)
                BarProgress(progress: work, color: Theme.orange, height: 6)
            }
        }
    }

    @ViewBuilder private var tasksWidget: some View {
        if ek.hasReminders {
            let today = ek.reminders.filter(EventKitService.isToday)
            let open = today.count
            let done = ek.completedToday
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\(done)/\(done + open)").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                    Text(tr("selesai hari ini", "done today")).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                }
                BarProgress(progress: done + open > 0 ? Double(done) / Double(done + open) : 0, color: Theme.accent, height: 5)
                if today.isEmpty {
                    Text(tr("Semua beres 🎉", "All done 🎉")).font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
                } else {
                    ForEach(today.prefix(3), id: \.calendarItemIdentifier) { r in DashboardReminderRow(reminder: r) }
                    if today.count > 3 {
                        Text(tr("+\(today.count - 3) lagi", "+\(today.count - 3) more"))
                            .font(.system(size: 10.5)).foregroundStyle(Theme.tertiary)
                    }
                }
            }
        } else {
            hint(tr("Ketuk untuk mengizinkan Pengingat", "Tap to allow Reminders"))
        }
    }

    @ViewBuilder private var healthWidget: some View {
        let d = health.data
        HStack(spacing: 10) {
            ActivityRings(move: (d?.moveKcal ?? 0) / max(1, d?.moveGoal ?? 1),
                          exercise: (d?.exerciseMin ?? 0) / max(1, d?.exerciseGoal ?? 30),
                          stand: (d?.standHours ?? 0) / max(1, d?.standGoal ?? 12), size: 58)
            VStack(alignment: .leading, spacing: 3) {
                if let steps = d?.steps {
                    Text(steps.formatted(.number.precision(.fractionLength(0)))).font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                    Text(tr("langkah", "steps")).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                } else {
                    Text(tr("Belum terhubung", "Not connected")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                }
                Label("\(health.water)/\(health.waterGoal)", systemImage: "drop.fill")
                    .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.accent)
            }
        }
    }

    @ViewBuilder private var weatherWidget: some View {
        if let w = weather.now {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Int(w.temp.rounded()))°").font(.system(size: 30, weight: .light)).foregroundStyle(.white)
                    Text(WeatherService.text(w.code)).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text("\(w.place) · H:\(Int(w.high.rounded()))° L:\(Int(w.low.rounded()))°")
                        .font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: WeatherService.symbol(w.code, day: w.isDay))
                    .symbolRenderingMode(.multicolor).font(.system(size: 26))
            }
        } else {
            hint(tr("Memuat cuaca…", "Loading weather…"))
        }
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
