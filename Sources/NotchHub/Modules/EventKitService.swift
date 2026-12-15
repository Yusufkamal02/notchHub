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
    @Published var events: [EKEvent] = []   // settable for Snapshot
    @Published var reminders: [EKReminder] = []   // settable for Snapshot
    @Published private(set) var completedToday: Int = 0
    /// Reminders completed in the last 30 days (newest first), for "Tampilkan selesai".
    @Published private(set) var completed: [EKReminder] = []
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
        if Self.forceGranted { return }   // Snapshot: keep the sample data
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
                switch (Self.dueDate(a), Self.dueDate(b)) {
                case let (x?, y?): return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return (a.creationDate ?? .distantPast) < (b.creationDate ?? .distantPast)
                }
            }
            DispatchQueue.main.async { self?.reminders = sorted }
        }
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let since = Calendar.current.date(byAdding: .day, value: -30, to: startOfDay)!
        let done = store.predicateForCompletedReminders(withCompletionDateStarting: since, ending: Date().addingTimeInterval(60), calendars: nil)
        store.fetchReminders(matching: done) { [weak self] items in
            let list = (items ?? []).sorted { ($0.completionDate ?? .distantPast) > ($1.completionDate ?? .distantPast) }
            let today = list.filter { ($0.completionDate ?? .distantPast) >= startOfDay }.count
            DispatchQueue.main.async {
                self?.completed = list
                self?.completedToday = today
            }
        }
    }

    /// The live copy of a reminder (objects from an earlier fetch can be stale).
    private func fresh(_ r: EKReminder) -> EKReminder? {
        store.calendarItem(withIdentifier: r.calendarItemIdentifier) as? EKReminder ?? r
    }

    @discardableResult
    private func commit(_ what: String, _ r: EKReminder, _ change: (EKReminder) -> Void) -> Bool {
        guard let live = fresh(r) else { return false }
        change(live)
        do {
            try store.save(live, commit: true)
            loadReminders()
            return true
        } catch {
            NSLog("NotchHub: reminder \(what) failed: \(error.localizedDescription)")
            NotchController.shared.showToast(tr("Gagal menyimpan ke Pengingat", "Couldn't save to Reminders"), icon: "exclamationmark.triangle")
            loadReminders()
            return false
        }
    }

    @discardableResult
    func setCompleted(_ r: EKReminder, _ done: Bool) -> Bool {
        commit("complete", r) { $0.isCompleted = done }
    }

    @discardableResult
    func rename(_ r: EKReminder, to title: String) -> Bool {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return false }
        return commit("rename", r) { $0.title = t }
    }

    /// `days` from today, or nil to clear the due date.
    @discardableResult
    func setDue(_ r: EKReminder, days: Int?) -> Bool {
        commit("due", r) { live in
            if let days, let d = Calendar.current.date(byAdding: .day, value: days, to: Date()) {
                live.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day], from: d)
            } else {
                live.dueDateComponents = nil
            }
        }
    }

    @discardableResult
    func togglePriority(_ r: EKReminder) -> Bool {
        commit("priority", r) { $0.priority = ($0.priority >= 1 && $0.priority <= 4) ? 0 : 1 }
    }

    @discardableResult
    func delete(_ r: EKReminder) -> Bool {
        guard let live = fresh(r) else { return false }
        do {
            try store.remove(live, commit: true)
            withAnimation(.easeOut(duration: 0.2)) {
                reminders.removeAll { $0.calendarItemIdentifier == r.calendarItemIdentifier }
                completed.removeAll { $0.calendarItemIdentifier == r.calendarItemIdentifier }
            }
            loadReminders()
            return true
        } catch {
            NSLog("NotchHub: reminder delete failed: \(error.localizedDescription)")
            NotchController.shared.showToast(tr("Gagal menghapus pengingat", "Couldn't delete reminder"), icon: "exclamationmark.triangle")
            return false
        }
    }

    @discardableResult
    func addReminder(_ title: String, list: EKCalendar?, dueToday: Bool) -> EKReminder? {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, hasReminders else { return nil }
        let r = EKReminder(eventStore: store)
        r.title = t
        r.calendar = list ?? store.defaultCalendarForNewReminders()
        if dueToday {
            r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        }
        do {
            try store.save(r, commit: true)
        } catch {
            NSLog("NotchHub: reminder add failed: \(error.localizedDescription)")
            return nil
        }
        loadReminders()
        return r
    }

    /// `DateComponents.date` is nil when the components carry no calendar (often the case
    /// for due dates), so resolve them with the current calendar instead.
    static func dueDate(_ r: EKReminder) -> Date? {
        guard let c = r.dueDateComponents else { return nil }
        if let d = c.date { return d }
        var cal = c.calendar ?? Calendar.current
        if let tz = c.timeZone { cal.timeZone = tz }
        return cal.date(from: c)
    }

    static func isToday(_ r: EKReminder) -> Bool {
        guard let d = dueDate(r) else { return false }
        return d < Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))!
    }
}

extension EKCalendar {
    var swiftColor: Color { Color(nsColor: color ?? .systemBlue) }
}
