import AppKit
import EventKit
import SwiftUI

struct CalendarModuleView: View {
    @ObservedObject var ek = EventKitService.shared
    @ObservedObject var ui = CalendarUIState.shared
    @Local private var selected = Calendar.current.startOfDay(for: Date())

    var body: some View {
        Group {
            if ek.hasEvents {
                if ui.weekMode && ui.draft == nil {
                    WeekView()
                } else {
                    HStack(spacing: 14) {
                        MonthGrid(selected: $selected)
                            .frame(width: 330)
                        if ui.draft != nil {
                            EventEditor()
                        } else {
                            AgendaList(day: selected)
                        }
                    }
                }
            } else {
                PermissionCard(icon: "calendar.badge.exclamationmark",
                               title: tr("Izinkan akses Kalender", "Allow Calendar access"),
                               message: tr("NotchHub membaca acara dari app Kalender (iCloud, Google, Exchange yang sudah ditambahkan di Mac).",
                                           "NotchHub reads events from the Calendar app (iCloud, Google, Exchange accounts on this Mac)."),
                               button: ek.eventsAccess == .notDetermined ? tr("Izinkan", "Allow") : L.t("ax.button"),
                               action: { ek.requestEvents() })
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 16)
        .onAppear { ek.requestIfNeeded(events: true) }
    }
}

struct MonthGrid: View {
    @ObservedObject var ek = EventKitService.shared
    @Binding var selected: Date

    private var cal: Calendar {
        var c = Calendar.current
        c.locale = appLocale
        return c
    }

    private var days: [Date?] {
        let comps = cal.dateComponents([.year, .month], from: ek.month)
        guard let first = cal.date(from: comps),
              let range = cal.range(of: .day, in: .month, for: first) else { return [] }
        let weekday = cal.component(.weekday, from: first)
        let lead = (weekday - cal.firstWeekday + 7) % 7
        var out: [Date?] = Array(repeating: nil, count: lead)
        for d in range { out.append(cal.date(byAdding: .day, value: d - 1, to: first)) }
        while out.count % 7 != 0 { out.append(nil) }
        return out
    }

    private var weekdaySymbols: [String] {
        let s = cal.veryShortStandaloneWeekdaySymbols
        let i = cal.firstWeekday - 1
        return Array(s[i...] + s[..<i])
    }

    var body: some View {
        Card(padding: 12) {
            VStack(spacing: 6) {
                HStack {
                    Text(ek.month.formatted("MMMMyyyy"))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Button { ek.changeMonth(by: -1) } label: { Image(systemName: "chevron.left") }
                        .buttonStyle(.plain).foregroundStyle(Theme.red)
                    Button(tr("Hari Ini", "Today")) {
                        ek.month = Calendar.current.startOfDay(for: Date())
                        ek.changeMonth(by: 0)
                        selected = Calendar.current.startOfDay(for: Date())
                    }
                    .buttonStyle(.plain).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.red)
                    Button { ek.changeMonth(by: 1) } label: { Image(systemName: "chevron.right") }
                        .buttonStyle(.plain).foregroundStyle(Theme.red)
                }
                .font(.system(size: 12, weight: .bold))
                let rows = days.count / 7
                Grid(horizontalSpacing: 2, verticalSpacing: rows > 5 ? 0 : 2) {
                    GridRow {
                        ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, s in
                            Text(s).font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.tertiary)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    ForEach(0..<rows, id: \.self) { r in
                        GridRow {
                            ForEach(0..<7, id: \.self) { c in
                                dayCell(days[r * 7 + c])
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func dayCell(_ day: Date?) -> some View {
        if let day {
            let isToday = cal.isDateInToday(day)
            let isSel = cal.isDate(day, inSameDayAs: selected)
            let dots = Array(Set(ek.events(on: day).map(\.calendar.calendarIdentifier))).prefix(3)
            Button { selected = day } label: {
                VStack(spacing: 1) {
                    Text("\(cal.component(.day, from: day))")
                        .font(.system(size: 11.5, weight: isToday || isSel ? .bold : .regular))
                        .foregroundStyle(isToday ? .white : (isSel ? .black : .white.opacity(0.9)))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(isToday ? Theme.red : (isSel ? Color.white : .clear)))
                    HStack(spacing: 2) {
                        ForEach(Array(dots), id: \.self) { id in
                            Circle().fill(ek.events.first { $0.calendar.calendarIdentifier == id }?.calendar.swiftColor ?? .gray)
                                .frame(width: 4, height: 4)
                        }
                    }
                    .frame(height: 3)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
        }
    }
}

struct AgendaList: View {
    @ObservedObject var ek = EventKitService.shared
    let day: Date

    var body: some View {
        let items = ek.events(on: day)
        Card(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(Calendar.current.isDateInToday(day) ? tr("Hari Ini", "Today") : day.formatted("EEEEdMMMM"))
                        .font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                    Text(day.formatted("EEEEdMMMM")).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                        .opacity(Calendar.current.isDateInToday(day) ? 1 : 0)
                    Spacer()
                    CalendarModeToggle()
                    Text(tr("\(items.count) acara", "\(items.count) events"))
                        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.secondary)
                    Button { CalendarUIState.shared.draft = EventDraft(day: day) } label: {
                        Label(tr("Acara baru", "New event"), systemImage: "plus")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.red)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(Theme.red.opacity(0.15)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                if items.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "calendar").font(.system(size: 24)).foregroundStyle(Theme.tertiary)
                        Text(tr("Tidak ada acara", "No events")).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 6) {
                            ForEach(items, id: \.calendarItemIdentifier) { ev in EventRow(event: ev) }
                        }
                    }
                }
            }
        }
    }
}

struct EventRow: View {
    let event: EKEvent

    var body: some View {
        let now = Date()
        let isNow = event.startDate <= now && event.endDate > now
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(event.calendar.swiftColor).frame(width: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.isAllDay ? tr("Sepanjang hari", "All day")
                                    : "\(event.startDate.formatted("HHmm")) – \(event.endDate.formatted("HHmm"))")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(isNow ? event.calendar.swiftColor : Theme.secondary)
                Text(event.title ?? "")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let loc = event.location, !loc.isEmpty {
                    Label(loc, systemImage: "mappin.and.ellipse")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            if event.endDate > now { JoinButton(event: event) }
            if isNow {
                Text(tr("Sekarang", "Now")).font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(event.calendar.swiftColor))
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)
        .background(RoundedRectangle(cornerRadius: 10).fill(event.calendar.swiftColor.opacity(isNow ? 0.22 : 0.1)))
        .contentShape(Rectangle())
        .onTapGesture { CalendarUIState.shared.draft = EventDraft(event) }
        .contextMenu {
            let editable = event.calendar?.allowsContentModifications ?? false
            Button(editable ? tr("Ubah…", "Edit…") : tr("Lihat detail", "Show details")) { CalendarUIState.shared.draft = EventDraft(event) }
            if let (url, service) = event.meetingURL { Button(tr("Gabung \(service.rawValue)", "Join \(service.rawValue)")) { NSWorkspace.shared.open(url) } }
            if let url = event.url { Button(tr("Buka tautan", "Open link")) { NSWorkspace.shared.open(url) } }
            if editable {
                Divider()
                if event.hasRecurrenceRules {
                    Button(tr("Hapus acara ini saja", "Delete This Event Only"), role: .destructive) { EventKitService.shared.deleteEvent(event) }
                    Button(tr("Hapus semua acara berikutnya", "Delete All Future Events"), role: .destructive) { EventKitService.shared.deleteEvent(event, future: true) }
                } else {
                    Button(tr("Hapus", "Delete"), role: .destructive) { EventKitService.shared.deleteEvent(event) }
                }
            }
        }
    }
}
