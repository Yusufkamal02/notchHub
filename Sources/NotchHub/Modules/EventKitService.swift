import AppKit
import EventKit
import SwiftUI

/// Calendar events + Reminders via EventKit. Access is requested the first time
/// the Kalender / Tugas module is opened.
final class EventKitService: ObservableObject {
    static let shared = EventKitService()

    let store = EKEventStore()

    @Published private(set) var eventsAccess = EKEventStore.authorizationStatus(for: .event)
    @Published private(set) var remindersAccess = EKEventStore.authorizationStatus(for: .reminder)
    /// Events of the visible month (± a week), sorted.
    @Published private(set) var events: [EKEvent] = []
    @Published private(set) var reminders: [EKReminder] = []
    @Published private(set) var completedToday: Int = 0
    @Published private(set) var reminderLists: [EKCalendar] = []
    @Published var month: Date = Calendar.current.startOfDay(for: Date())

    private var notifiedEventIDs = Set<String>()
    private var upcomingTimer: Timer?

    private init() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.reload()
        }
        upcomingTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.checkUpcoming()
        }
        reload()
    }

    static func granted(_ s: EKAuthorizationStatus) -> Bool {
        if #available(macOS 14.0, *) { return s == .fullAccess || s == .authorized }
        return s == .authorized
    }

    /// Snapshot mode renders the granted layouts with sample data.
    static var forceGranted = false
    var hasEvents: Bool { Self.forceGranted || Self.granted(eventsAccess) }
    var hasReminders: Bool { Self.forceGranted || Self.granted(remindersAccess) }

    func requestEvents() {
        if eventsAccess == .denied || eventsAccess == .restricted {
            openSystemSettings("Privacy_Calendars"); return
        }
        store.requestFullAccessToEvents { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.eventsAccess = EKEventStore.authorizationStatus(for: .event)
                self?.reload()
            }
        }
    }

    func requestReminders() {
        if remindersAccess == .denied || remindersAccess == .restricted {
            openSystemSettings("Privacy_Reminders"); return
        }
        store.requestFullAccessToReminders { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.remindersAccess = EKEventStore.authorizationStatus(for: .reminder)
                self?.reload()
            }
        }
    }

    /// Ask for access only if the user has never been asked.
    func requestIfNeeded(events: Bool) {
        if events, eventsAccess == .notDetermined { requestEvents() }
        if !events, remindersAccess == .notDetermined { requestReminders() }
    }

    func reload() {
        eventsAccess = EKEventStore.authorizationStatus(for: .event)
        remindersAccess = EKEventStore.authorizationStatus(for: .reminder)
        if hasEvents { loadEvents() }
        if hasReminders { loadReminders() }
    }

    // MARK: Events

    private func loadEvents() {
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month], from: month)
        let first = cal.date(from: comps) ?? Date()
        let start = cal.date(byAdding: .day, value: -7, to: first)!
        let end = cal.date(byAdding: .day, value: 45, to: first)!
        // Always include the next 7 days for Dashboard / Progres Hari.
        let today = cal.startOfDay(for: Date())
        let s = min(start, today), e = max(end, cal.date(byAdding: .day, value: 8, to: today)!)
        let pred = store.predicateForEvents(withStart: s, end: e, calendars: nil)
        events = store.events(matching: pred).sorted { $0.startDate < $1.startDate }
    }

    func events(on day: Date) -> [EKEvent] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        let end = cal.date(byAdding: .day, value: 1, to: start)!
        return events.filter { $0.startDate < end && $0.endDate > start }
    }

    var nextEvent: EKEvent? {
        let now = Date()
        return events.first { !$0.isAllDay && $0.endDate > now }
    }

    func changeMonth(by delta: Int) {
        month = Calendar.current.date(byAdding: .month, value: delta, to: month) ?? month
        if hasEvents { loadEvents() }
    }

    private func checkUpcoming() {
        guard hasEvents else { return }
        let now = Date()
        for ev in events where !ev.isAllDay {
            let mins = ev.startDate.timeIntervalSince(now) / 60
            if mins > 0, mins <= 5.5, let id = ev.eventIdentifier, !notifiedEventIDs.contains(id) {
                notifiedEventIDs.insert(id)
                let m = max(1, Int(mins.rounded()))
                NotchController.shared.showToast(tr("\(ev.title ?? "Acara") mulai \(m) menit lagi",
                                                    "\(ev.title ?? "Event") starts in \(m) min"), icon: "calendar")
            }
        }
    }

    // MARK: Reminders

    private func loadReminders() {
        reminderLists = store.calendars(for: .reminder).sorted { $0.title < $1.title }
        let pred = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        store.fetchReminders(matching: pred) { [weak self] items in
            let sorted = (items ?? []).sorted { a, b in
                switch (a.dueDateComponents?.date, b.dueDateComponents?.date) {
                case let (x?, y?): return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return (a.creationDate ?? .distantPast) < (b.creationDate ?? .distantPast)
                }
            }
            DispatchQueue.main.async { self?.reminders = sorted }
        }
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let done = store.predicateForCompletedReminders(withCompletionDateStarting: startOfDay, ending: Date().addingTimeInterval(60), calendars: nil)
        store.fetchReminders(matching: done) { [weak self] items in
            DispatchQueue.main.async { self?.completedToday = items?.count ?? 0 }
        }
    }

    func complete(_ r: EKReminder) {
        r.isCompleted = true
        try? store.save(r, commit: true)
        withAnimation(.easeOut(duration: 0.25)) {
            reminders.removeAll { $0.calendarItemIdentifier == r.calendarItemIdentifier }
        }
        completedToday += 1
    }

    func addReminder(_ title: String, list: EKCalendar?, dueToday: Bool) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, hasReminders else { return }
        let r = EKReminder(eventStore: store)
        r.title = t
        r.calendar = list ?? store.defaultCalendarForNewReminders()
        if dueToday {
            r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        }
        try? store.save(r, commit: true)
        loadReminders()
    }

    static func dueDate(_ r: EKReminder) -> Date? { r.dueDateComponents?.date }

    static func isToday(_ r: EKReminder) -> Bool {
        guard let d = dueDate(r) else { return false }
        return d < Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))!
    }
}

extension EKCalendar {
    var swiftColor: Color { Color(nsColor: color ?? .systemBlue) }
}
