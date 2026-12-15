import EventKit
import SwiftUI

// MARK: - Repeat

/// The repeat choices of Reminders / Calendar. `.custom` keeps a rule NotchHub can't
/// edit (e.g. "every 3rd Tuesday") unchanged.
enum RepeatOption: String, CaseIterable, Identifiable {
    case none, daily, weekdays, weekly, biweekly, monthly, yearly, custom
    var id: String { rawValue }

    static var choices: [RepeatOption] { [.none, .daily, .weekdays, .weekly, .biweekly, .monthly, .yearly] }

    var title: String {
        switch self {
        case .none: return tr("Tidak", "Never")
        case .daily: return tr("Setiap hari", "Daily")
        case .weekdays: return tr("Hari kerja", "Weekdays")
        case .weekly: return tr("Setiap minggu", "Weekly")
        case .biweekly: return tr("Setiap 2 minggu", "Biweekly")
        case .monthly: return tr("Setiap bulan", "Monthly")
        case .yearly: return tr("Setiap tahun", "Yearly")
        case .custom: return tr("Khusus", "Custom")
        }
    }

    var rule: EKRecurrenceRule? {
        switch self {
        case .none, .custom: return nil
        case .daily: return EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: nil)
        case .weekly: return EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: nil)
        case .biweekly: return EKRecurrenceRule(recurrenceWith: .weekly, interval: 2, end: nil)
        case .monthly: return EKRecurrenceRule(recurrenceWith: .monthly, interval: 1, end: nil)
        case .yearly: return EKRecurrenceRule(recurrenceWith: .yearly, interval: 1, end: nil)
        case .weekdays:
            let days = [EKWeekday.monday, .tuesday, .wednesday, .thursday, .friday].map { EKRecurrenceDayOfWeek($0) }
            return EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, daysOfTheWeek: days, daysOfTheMonth: nil,
                                    monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: nil)
        }
    }

    static func from(_ rules: [EKRecurrenceRule]?) -> RepeatOption {
        guard let r = rules?.first else { return .none }
        if (rules?.count ?? 0) > 1 || r.recurrenceEnd != nil || r.daysOfTheMonth != nil || r.setPositions != nil { return .custom }
        let days = r.daysOfTheWeek ?? []
        switch (r.frequency, r.interval) {
        case (.daily, 1): return days.isEmpty ? .daily : .custom
        case (.weekly, 1):
            if days.isEmpty || days.count == 1 { return .weekly }
            let set = Set(days.map { $0.dayOfTheWeek.rawValue })
            return set == Set(2...6) ? .weekdays : .custom
        case (.weekly, 2): return days.count <= 1 ? .biweekly : .custom
        case (.monthly, 1): return days.isEmpty ? .monthly : .custom
        case (.yearly, 1): return .yearly
        default: return .custom
        }
    }

    /// Short label shown under a row ("↻ Setiap minggu").
    static func label(_ rules: [EKRecurrenceRule]?) -> String? {
        let o = from(rules)
        return o == .none ? nil : o.title
    }
}

// MARK: - Alerts (Calendar)

enum AlertOption: Int, CaseIterable, Identifiable {
    case none = -1, atTime = 0, min5 = 5, min10 = 10, min15 = 15, min30 = 30, hour1 = 60, hour2 = 120, day1 = 1440, week1 = 10080
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .none: return tr("Tidak ada", "None")
        case .atTime: return tr("Saat acara", "At time of event")
        case .min5: return tr("5 menit sebelumnya", "5 minutes before")
        case .min10: return tr("10 menit sebelumnya", "10 minutes before")
        case .min15: return tr("15 menit sebelumnya", "15 minutes before")
        case .min30: return tr("30 menit sebelumnya", "30 minutes before")
        case .hour1: return tr("1 jam sebelumnya", "1 hour before")
        case .hour2: return tr("2 jam sebelumnya", "2 hours before")
        case .day1: return tr("1 hari sebelumnya", "1 day before")
        case .week1: return tr("1 minggu sebelumnya", "1 week before")
        }
    }

    static func from(_ alarms: [EKAlarm]?) -> AlertOption {
        guard let a = alarms?.first(where: { $0.absoluteDate == nil }) else { return .none }
        return AlertOption(rawValue: Int((-a.relativeOffset / 60).rounded())) ?? .min10
    }
}

// MARK: - Priority (Reminders)

enum PriorityOption: Int, CaseIterable, Identifiable {
    case none = 0, low = 9, medium = 5, high = 1
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .none: return tr("Tidak ada", "None")
        case .low: return tr("Rendah", "Low")
        case .medium: return tr("Sedang", "Medium")
        case .high: return tr("Tinggi", "High")
        }
    }

    /// EventKit: 1–4 high, 5 medium, 6–9 low.
    static func from(_ p: Int) -> PriorityOption {
        switch p {
        case 1...4: return .high
        case 5: return .medium
        case 6...9: return .low
        default: return .none
        }
    }

    var marks: String {
        switch self {
        case .none: return ""
        case .low: return "!"
        case .medium: return "!!"
        case .high: return "!!!"
        }
    }
}

// MARK: - Drafts

struct ReminderDraft {
    var id: String?               // calendarItemIdentifier of the reminder being edited
    var title = ""
    var notes = ""
    var url = ""
    var hasDate = false
    var hasTime = false
    var date = Date()
    var repeatRule: RepeatOption = .none
    var listID: String?
    var priority: PriorityOption = .none

    init() {}

    init(_ r: EKReminder) {
        id = r.calendarItemIdentifier
        title = r.title ?? ""
        notes = r.notes ?? ""
        url = r.url?.absoluteString ?? ""
        if let d = EventKitService.dueDate(r) {
            hasDate = true
            hasTime = r.dueDateComponents?.hour != nil
            date = d
        }
        repeatRule = RepeatOption.from(r.recurrenceRules)
        listID = r.calendar?.calendarIdentifier
        priority = PriorityOption.from(r.priority)
    }
}

struct EventDraft {
    var event: EKEvent?           // the occurrence being edited
    var title = ""
    var location = ""
    var notes = ""
    var url = ""
    var allDay = false
    var start = Date()
    var end = Date().addingTimeInterval(3600)
    var calendarID: String?
    var alert: AlertOption = .min10
    var repeatRule: RepeatOption = .none

    var isRecurring: Bool { event?.hasRecurrenceRules ?? false }

    init(day: Date) {
        let cal = Calendar.current
        let now = Date()
        var s: Date
        if cal.isDateInToday(day) {
            let nextHour = cal.date(byAdding: .hour, value: 1, to: now)!
            s = cal.date(bySettingHour: cal.component(.hour, from: nextHour), minute: 0, second: 0, of: nextHour) ?? nextHour
        } else {
            s = cal.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
        }
        start = s
        end = s.addingTimeInterval(3600)
        calendarID = EventKitService.shared.store.defaultCalendarForNewEvents?.calendarIdentifier
    }

    init(_ e: EKEvent) {
        event = e
        title = e.title ?? ""
        location = e.location ?? ""
        notes = e.notes ?? ""
        url = e.url?.absoluteString ?? ""
        allDay = e.isAllDay
        start = e.startDate
        end = e.endDate
        calendarID = e.calendar?.calendarIdentifier
        alert = AlertOption.from(e.alarms)
        repeatRule = RepeatOption.from(e.recurrenceRules)
    }
}

// MARK: - Form pieces

/// One labelled row in an editor: "Tanggal  [field]".
struct FormRow<Content: View>: View {
    let icon: String
    let color: Color
    let label: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(color))
            Text(label).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white)
            Spacer(minLength: 6)
            content()
        }
        .frame(height: 28)
    }
}

/// Plain text field on the dark field background.
struct FieldBox: View {
    let placeholder: String
    @Binding var text: String
    var size: CGFloat = 13
    var weight: Font.Weight = .regular
    var height: CGFloat = 28

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: size, weight: weight))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.field))
    }
}

/// Multi-line notes field.
struct NotesBox: View {
    let placeholder: String
    @Binding var text: String

    var body: some View {
        TextField(placeholder, text: $text, axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .foregroundStyle(.white)
            .lineLimit(3...6)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.field))
    }
}

func normalizedURL(_ s: String) -> URL? {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return nil }
    if t.contains("://") { return URL(string: t) }
    return URL(string: "https://" + t)
}
