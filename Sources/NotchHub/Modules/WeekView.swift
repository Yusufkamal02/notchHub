import AppKit
import EventKit
import SwiftUI

// MARK: - Meeting links

enum MeetingService: String {
    case zoom = "Zoom", meet = "Google Meet", teams = "Teams", webex = "Webex", facetime = "FaceTime", other = "Rapat"

    var color: Color {
        switch self {
        case .zoom: return Color(red: 0.17, green: 0.55, blue: 1)
        case .meet: return Color(red: 0.0, green: 0.67, blue: 0.45)
        case .teams: return Color(red: 0.38, green: 0.39, blue: 0.85)
        case .webex: return Color(red: 0.0, green: 0.6, blue: 0.75)
        case .facetime: return Theme.spotify
        case .other: return Theme.accent
        }
    }
}

extension EKEvent {
    private static let meetingPattern = try! NSRegularExpression(pattern:
        #"https?://(?:[\w-]+\.)*(?:zoom\.us/(?:j|my|w|s)/[^\s<>"')]+|meet\.google\.com/[a-z]{3}-[a-z]{4}-[a-z]{3}[^\s<>"')]*|teams\.microsoft\.com/l/meetup-join/[^\s<>"')]+|teams\.live\.com/meet/[^\s<>"')]+|[\w-]+\.webex\.com/[^\s<>"')]+|facetime\.apple\.com/join[^\s<>"')]+)"#,
        options: [.caseInsensitive])

    /// The video-call link of the event (URL field, location or notes), like Calendar's "Join" button.
    var meetingURL: (URL, MeetingService)? {
        let fields = [url?.absoluteString, location, notes].compactMap { $0 }
        for text in fields {
            let range = NSRange(text.startIndex..., in: text)
            guard let m = Self.meetingPattern.firstMatch(in: text, range: range),
                  let r = Range(m.range, in: text),
                  let u = URL(string: String(text[r]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;>"))) else { continue }
            let host = u.host?.lowercased() ?? ""
            let service: MeetingService = host.contains("zoom") ? .zoom : host.contains("meet.google") ? .meet
                : host.contains("teams") ? .teams : host.contains("webex") ? .webex : host.contains("facetime") ? .facetime : .other
            return (u, service)
        }
        return nil
    }
}

/// "Gabung" pill: opens the call link and closes the notch.
struct JoinButton: View {
    let event: EKEvent
    var compact = false

    var body: some View {
        if let (url, service) = event.meetingURL {
            Button {
                NSWorkspace.shared.open(url)
                NotchController.shared.collapse(restoreFocus: false)
            } label: {
                Label(compact ? tr("Gabung", "Join") : tr("Gabung \(service.rawValue)", "Join \(service.rawValue)"),
                      systemImage: "video.fill")
                    .font(.system(size: compact ? 10.5 : 11.5, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, compact ? 7 : 9).padding(.vertical, 3)
                    .background(Capsule().fill(service.color))
                    .lineLimit(1).fixedSize()
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(url.absoluteString)
        }
    }
}

// MARK: - Week view

/// Seven day columns with the events of each day, like Calendar's week view
/// condensed to fit the notch. Click an event to edit it, a column's + to add one.
struct WeekView: View {
    @ObservedObject var ek = EventKitService.shared
    @ObservedObject var ui = CalendarUIState.shared

    private var cal: Calendar {
        var c = Calendar.current
        c.locale = appLocale
        return c
    }

    private var days: [Date] {
        let start = cal.dateInterval(of: .weekOfYear, for: ui.weekStart)?.start ?? ui.weekStart
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        let days = days
        Card(padding: 12) {
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Text(rangeTitle(days)).font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                    Spacer()
                    CalendarModeToggle()
                    Button { move(-1) } label: { Image(systemName: "chevron.left") }
                        .buttonStyle(.plain).foregroundStyle(Theme.red)
                    Button(tr("Minggu Ini", "This Week")) { ui.weekStart = Date(); reload() }
                        .buttonStyle(.plain).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.red)
                    Button { move(1) } label: { Image(systemName: "chevron.right") }
                        .buttonStyle(.plain).foregroundStyle(Theme.red)
                }
                .font(.system(size: 12, weight: .bold))
                HStack(alignment: .top, spacing: 6) {
                    ForEach(days, id: \.self) { day in column(day) }
                }
            }
        }
        .onAppear { reload() }
    }

    private func column(_ day: Date) -> some View {
        let isToday = cal.isDateInToday(day)
        let items = ek.events(on: day)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(day.formatted("EEE")).font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isToday ? Theme.red : Theme.secondary)
                Text("\(cal.component(.day, from: day))")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(isToday ? .white : .white.opacity(0.9))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(isToday ? Theme.red : .clear))
                Spacer(minLength: 0)
                Button { ui.draft = EventDraft(day: day) } label: {
                    Image(systemName: "plus").font(.system(size: 10, weight: .bold))
                        .frame(width: 18, height: 18).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(Theme.tertiary)
                .help(tr("Acara baru", "New event"))
            }
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 4) {
                    ForEach(items, id: \.calendarItemIdentifier) { ev in chip(ev) }
                    if items.isEmpty {
                        Text("—").font(.system(size: 11)).foregroundStyle(Theme.tertiary)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 4)
                    }
                }
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10).fill(isToday ? Theme.red.opacity(0.08) : Color.white.opacity(0.03)))
    }

    private func chip(_ ev: EKEvent) -> some View {
        let color = ev.calendar.swiftColor
        let now = Date()
        let past = ev.endDate < now
        return VStack(alignment: .leading, spacing: 2) {
            Text(ev.isAllDay ? tr("Sepanjang hari", "All day") : ev.startDate.formatted("HHmm"))
                .font(.system(size: 9.5, weight: .semibold).monospacedDigit()).foregroundStyle(color)
            Text(ev.title ?? "").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            if !past { JoinButton(event: ev, compact: true) }
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(color.opacity(0.18)))
        .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 1).fill(color).frame(width: 2.5).padding(.vertical, 3) }
        .opacity(past ? 0.55 : 1)
        .contentShape(Rectangle())
        .onTapGesture { ui.draft = EventDraft(ev) }
        .help("\(ev.title ?? "")\(ev.location.map { "\n" + $0 } ?? "")")
    }

    private func rangeTitle(_ days: [Date]) -> String {
        guard let a = days.first, let b = days.last else { return "" }
        if cal.component(.month, from: a) == cal.component(.month, from: b) {
            let d1 = cal.component(.day, from: a), d2 = cal.component(.day, from: b)
            return tr("\(d1)–\(d2) \(b.formatted("MMMMyyyy"))", "\(a.formatted("MMMM")) \(d1)–\(d2), \(cal.component(.year, from: b))")
        }
        return "\(a.formatted("dMMM")) – \(b.formatted("dMMMyyyy"))"
    }

    private func move(_ weeks: Int) {
        ui.weekStart = cal.date(byAdding: .weekOfYear, value: weeks, to: ui.weekStart) ?? ui.weekStart
        reload()
    }

    /// Loads the events around the shown week.
    private func reload() {
        ek.month = cal.dateInterval(of: .weekOfYear, for: ui.weekStart)?.start ?? ui.weekStart
        ek.changeMonth(by: 0)
    }
}

/// Month ⇄ week switch, shown in both headers.
struct CalendarModeToggle: View {
    @ObservedObject var ui = CalendarUIState.shared

    var body: some View {
        HStack(spacing: 0) {
            seg(tr("Bulan", "Month"), !ui.weekMode) { ui.weekMode = false }
            seg(tr("Minggu", "Week"), ui.weekMode) { ui.weekMode = true }
        }
        .padding(2)
        .background(Capsule().fill(Color.white.opacity(0.08)))
    }

    private func seg(_ title: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(on ? .black : Theme.secondary)
                .padding(.horizontal, 8).frame(height: 18)
                .background(Capsule().fill(on ? Color.white : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
