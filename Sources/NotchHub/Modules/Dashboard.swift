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
        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow {
                widget(.calendar) { nextEvent }
                widget(.pomodoro) { pomodoroWidget }
                widget(.media) { nowPlaying }.gridCellColumns(2)
            }
            GridRow {
                widget(.dayprogress) { dayProgress }
                widget(.tasks) { tasksWidget }
                widget(.health) { healthWidget }
                widget(.weather) { weatherWidget }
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
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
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
                        Text(eventTime(ev)).font(.system(size: 12, weight: .medium)).foregroundStyle(ev.calendar.swiftColor)
                    }
                }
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
                    .lineLimit(1).minimumScaleFactor(0.6).fixedSize()
                Text(pomodoro.phase.title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(pomodoro.phase.color)
                Text(tr("\(pomodoro.sessionsToday) sesi hari ini", "\(pomodoro.sessionsToday) sessions today"))
                    .font(.system(size: 11)).foregroundStyle(Theme.tertiary).lineLimit(1).fixedSize()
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
            let open = ek.reminders.filter(EventKitService.isToday).count
            let done = ek.completedToday
            VStack(alignment: .leading, spacing: 6) {
                Text("\(done)/\(done + open)").font(.system(size: 26, weight: .bold)).foregroundStyle(.white)
                Text(tr("selesai hari ini", "done today")).font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
                BarProgress(progress: done + open > 0 ? Double(done) / Double(done + open) : 0, color: Theme.accent, height: 6)
                if let first = ek.reminders.first(where: EventKitService.isToday) {
                    Text("○ \(first.title ?? "")").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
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
                    Text(WeatherService.text(w.code)).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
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
