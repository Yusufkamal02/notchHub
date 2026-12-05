import EventKit
import SwiftUI

enum TaskFilter: Hashable {
    case today, scheduled, all, priority
    case list(String)
}

/// Shared so the ⌃⌥T hotkey can focus the quick-add field.
final class TasksUIState: ObservableObject {
    static let shared = TasksUIState()
    @Published var focusRequest = 0
}

struct TasksModuleView: View {
    @ObservedObject var ek = EventKitService.shared
    @ObservedObject var ui = TasksUIState.shared
    @Local private var filter: TaskFilter = .today
    @Local private var newTitle = ""
    @FocusState private var addFocused: Bool

    private func items(_ f: TaskFilter) -> [EKReminder] {
        switch f {
        case .today: return ek.reminders.filter(EventKitService.isToday)
        case .scheduled: return ek.reminders.filter { $0.dueDateComponents != nil }
        case .all: return ek.reminders
        case .priority: return ek.reminders.filter { $0.priority >= 1 && $0.priority <= 4 }
        case .list(let id): return ek.reminders.filter { $0.calendar.calendarIdentifier == id }
        }
    }

    private func title(_ f: TaskFilter) -> String {
        switch f {
        case .today: return tr("Hari Ini", "Today")
        case .scheduled: return tr("Terjadwal", "Scheduled")
        case .all: return tr("Semua", "All")
        case .priority: return tr("Ditandai", "Flagged")
        case .list(let id): return ek.reminderLists.first { $0.calendarIdentifier == id }?.title ?? ""
        }
    }

    private func color(_ f: TaskFilter) -> Color {
        switch f {
        case .today: return Theme.accent
        case .scheduled: return Theme.red
        case .all: return Color(white: 0.45)
        case .priority: return Theme.orange
        case .list(let id): return ek.reminderLists.first { $0.calendarIdentifier == id }?.swiftColor ?? Theme.accent
        }
    }

    var body: some View {
        Group {
            if ek.hasReminders {
                HStack(spacing: 14) {
                    sidebar.frame(width: 330)
                    list
                }
            } else {
                PermissionCard(icon: "checklist",
                               title: tr("Izinkan akses Pengingat", "Allow Reminders access"),
                               message: tr("Tugas diambil langsung dari app Pengingat dan tersinkron dengan iPhone lewat iCloud.",
                                           "Tasks come straight from the Reminders app and sync with iPhone via iCloud."),
                               button: ek.remindersAccess == .notDetermined ? tr("Izinkan", "Allow") : L.t("ax.button"),
                               action: { ek.requestReminders() })
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 16)
        .onAppear { ek.requestIfNeeded(events: false) }
        .onChange(of: ui.focusRequest) { _, _ in addFocused = true }
    }

    private var sidebar: some View {
        VStack(spacing: 8) {
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow { tile(.today, icon: "calendar.circle.fill"); tile(.scheduled, icon: "calendar.badge.clock") }
                GridRow { tile(.all, icon: "tray.circle.fill"); tile(.priority, icon: "flag.circle.fill") }
            }
            Card(padding: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    SectionLabel(text: tr("Daftar Saya", "My Lists"))
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 2) {
                            ForEach(ek.reminderLists, id: \.calendarIdentifier) { cal in
                                let f = TaskFilter.list(cal.calendarIdentifier)
                                Button { filter = f } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "list.bullet.circle.fill")
                                            .font(.system(size: 17)).foregroundStyle(cal.swiftColor)
                                        Text(cal.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white)
                                        Spacer()
                                        Text("\(items(f).count)").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                                    }
                                    .padding(.horizontal, 6).padding(.vertical, 4)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(filter == f ? Color.white.opacity(0.1) : .clear))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }

    private func tile(_ f: TaskFilter, icon: String) -> some View {
        Button { filter = f } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: icon).font(.system(size: 22)).foregroundStyle(color(f))
                    Spacer()
                    Text("\(items(f).count)").font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                }
                Text(title(f)).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12).fill(filter == f ? color(f).opacity(0.25) : Theme.card))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var list: some View {
        let rows = items(filter)
        return Card(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(title(filter)).font(.system(size: 18, weight: .bold)).foregroundStyle(color(filter))
                    Spacer()
                    Text(tr("\(ek.completedToday) selesai hari ini", "\(ek.completedToday) done today"))
                        .font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
                }
                HStack(spacing: 8) {
                    Image(systemName: "plus.circle.fill").foregroundStyle(color(filter))
                    TextField(tr("Pengingat baru… (⌃⌥T)", "New reminder… (⌃⌥T)"), text: $newTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .focused($addFocused)
                        .onSubmit {
                            var target: EKCalendar?
                            if case .list(let id) = filter { target = ek.reminderLists.first { $0.calendarIdentifier == id } }
                            ek.addReminder(newTitle, list: target, dueToday: filter == .today)
                            newTitle = ""
                        }
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.field))
                if rows.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "checkmark.circle").font(.system(size: 26)).foregroundStyle(Theme.tertiary)
                        Text(tr("Semua beres", "All done")).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 0) {
                            ForEach(rows, id: \.calendarItemIdentifier) { r in
                                ReminderRow(reminder: r)
                                Divider().overlay(Color.white.opacity(0.06)).padding(.leading, 32)
                            }
                        }
                    }
                }
            }
        }
    }
}

struct ReminderRow: View {
    let reminder: EKReminder
    @Local private var checked = false

    var body: some View {
        let color = reminder.calendar.swiftColor
        HStack(alignment: .top, spacing: 10) {
            Button {
                checked = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { EventKitService.shared.complete(reminder) }
            } label: {
                ZStack {
                    Circle().stroke(color, lineWidth: 1.6)
                    if checked { Circle().fill(color).padding(3) }
                }
                .frame(width: 18, height: 18)
            }
            .buttonStyle(.plain)
            .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if reminder.priority >= 1 && reminder.priority <= 4 {
                        Text("!!!").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.orange)
                    }
                    Text(reminder.title ?? "").font(.system(size: 13)).foregroundStyle(.white).lineLimit(1)
                }
                if let due = EventKitService.dueDate(reminder) {
                    let overdue = due < Calendar.current.startOfDay(for: Date())
                    Text(dueText(due))
                        .font(.system(size: 11))
                        .foregroundStyle(overdue ? Theme.red : Theme.secondary)
                }
            }
            Spacer()
            Text(reminder.calendar.title).font(.system(size: 10.5)).foregroundStyle(color.opacity(0.8))
        }
        .padding(.vertical, 6)
        .opacity(checked ? 0.5 : 1)
    }

    private func dueText(_ d: Date) -> String {
        let cal = Calendar.current
        let hasTime = reminder.dueDateComponents?.hour != nil
        let time = hasTime ? ", " + d.formatted("HHmm") : ""
        if cal.isDateInToday(d) { return tr("Hari ini", "Today") + time }
        if cal.isDateInTomorrow(d) { return tr("Besok", "Tomorrow") + time }
        if cal.isDateInYesterday(d) { return tr("Kemarin", "Yesterday") + time }
        return d.formatted("EEEdMMM") + time
    }
}
