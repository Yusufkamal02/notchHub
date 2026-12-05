import EventKit
import SwiftUI

struct DayProgressView: View {
    @EnvironmentObject var settings: AppSettings
    @ObservedObject var ek = EventKitService.shared

    private static let tips: [(String, String)] = [
        ("Aturan 20-20-20: setiap 20 menit, lihat sesuatu sejauh 6 meter selama 20 detik.",
         "20-20-20 rule: every 20 minutes, look at something 20 feet away for 20 seconds."),
        ("Kedipkan mata pelan 10 kali untuk melembapkan mata.", "Blink slowly 10 times to refresh your eyes."),
        ("Berdiri dan regangkan bahu sebentar.", "Stand up and stretch your shoulders for a moment."),
        ("Minum segelas air putih.", "Drink a glass of water."),
        ("Turunkan kecerahan layar bila ruangan redup.", "Lower screen brightness if the room is dim."),
        ("Pejamkan mata 30 detik dan tarik napas dalam.", "Close your eyes for 30 seconds and breathe deeply."),
    ]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            content(now: ctx.date)
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 16)
    }

    private func minutes(_ d: Date) -> Double {
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: d)
        return Double(c.hour! * 60 + c.minute!) + Double(c.second!) / 60
    }

    private func content(now: Date) -> some View {
        let m = minutes(now)
        let dayP = m / 1440
        let ws = Double(settings.workStart), we = Double(settings.workEnd)
        let workP = we > ws ? (m - ws) / (we - ws) : 0
        let bed = Double(settings.bedtime)
        var toBed = bed - m
        if toBed < -120 { toBed += 1440 }
        let tip = Self.tips[(Int(m) / 20) % Self.tips.count]

        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                tile(ring: dayP, color: Theme.accent,
                     title: tr("Hari ini", "Today"),
                     value: "\(Int(dayP * 100))%",
                     detail: tr("\(hm(1440 - m)) tersisa", "\(hm(1440 - m)) left"))
                tile(ring: min(1, max(0, workP)), color: Theme.orange,
                     title: tr("Jam kerja", "Work day") + " \(minutesToClock(settings.workStart))–\(minutesToClock(settings.workEnd))",
                     value: workP <= 0 ? tr("Belum mulai", "Not started") : (workP >= 1 ? tr("Selesai", "Done") : "\(Int(workP * 100))%"),
                     detail: workP <= 0 ? tr("mulai dalam \(hm(ws - m))", "starts in \(hm(ws - m))")
                                        : (workP >= 1 ? tr("kerja bagus hari ini", "nice work today")
                                                      : tr("\(hm(we - m)) lagi", "\(hm(we - m)) to go")))
                tile(ring: toBed > 0 ? 1 - min(1, toBed / 960) : 1, color: Color(red: 0.55, green: 0.45, blue: 1),
                     title: tr("Waktu tidur", "Bedtime") + " \(minutesToClock(settings.bedtime))",
                     value: toBed > 0 ? hm(toBed) : tr("Sudah lewat", "Past"),
                     detail: toBed > 0 ? tr("menuju waktu tidur", "until bedtime") : tr("saatnya istirahat 🌙", "time to rest 🌙"))
            }
            Card(padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    timeline(now: m)
                    HStack(spacing: 8) {
                        Image(systemName: "eye").foregroundStyle(Theme.spotify)
                        Text(tr(tip.0, tip.1)).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                }
            }
            .frame(height: 78)
        }
    }

    private func tile(ring: Double, color: Color, title: String, value: String, detail: String) -> some View {
        Card(padding: 14) {
            HStack(spacing: 14) {
                RingView(progress: ring, color: color, lineWidth: 8)
                    .frame(width: 62, height: 62)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
                    Text(value).font(.system(size: 24, weight: .bold).monospacedDigit()).foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text(detail).font(.system(size: 11.5)).foregroundStyle(color).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func timeline(now m: Double) -> some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .topLeading) {
                Capsule().fill(Color.white.opacity(0.08)).frame(height: 14).offset(y: 4)
                // Work hours band
                let ws = CGFloat(settings.workStart) / 1440 * w, we = CGFloat(settings.workEnd) / 1440 * w
                Capsule().fill(Theme.orange.opacity(0.18)).frame(width: max(0, we - ws), height: 14).offset(x: ws, y: 4)
                // Today's events
                ForEach(todaysEvents, id: \.calendarItemIdentifier) { ev in
                    let s = CGFloat(minutes(max(ev.startDate, Calendar.current.startOfDay(for: Date())))) / 1440 * w
                    let e = CGFloat(min(1440, minutes(ev.endDate) == 0 ? 1440 : minutes(ev.endDate))) / 1440 * w
                    RoundedRectangle(cornerRadius: 3).fill(ev.calendar.swiftColor)
                        .frame(width: max(3, e - s), height: 14).offset(x: s, y: 4)
                }
                // Now line
                Rectangle().fill(Theme.red).frame(width: 2, height: 22).offset(x: CGFloat(m / 1440) * w - 1)
                ForEach([0, 6, 12, 18, 24], id: \.self) { h in
                    Text(String(format: "%02d", h % 24)).font(.system(size: 9, weight: .medium))
                        .foregroundStyle(Theme.tertiary)
                        .offset(x: min(w - 12, CGFloat(h) / 24 * w), y: 22)
                }
            }
        }
        .frame(height: 32)
    }

    private var todaysEvents: [EKEvent] {
        ek.hasEvents ? ek.events(on: Date()).filter { !$0.isAllDay } : []
    }

    private func hm(_ minutes: Double) -> String {
        let t = max(0, Int(minutes))
        return t >= 60 ? tr("\(t / 60) j \(t % 60) m", "\(t / 60)h \(t % 60)m") : tr("\(t) m", "\(t)m")
    }
}
