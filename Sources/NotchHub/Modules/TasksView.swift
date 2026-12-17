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
    /// Selected row (⌫ deletes it).
    @Published var selectedID: String?
    /// Row being renamed inline.
    @Published var editingID: String?
    @Published var showCompleted = false
    /// Reminder open in the details editor (nil = the list is shown).
    @Published var draft: ReminderDraft?
    /// Ticked rows that stay visible briefly before they move to "Selesai" (like Reminders).
    @Published var pendingDone: Set<String> = []

    func toggle(_ r: EKReminder) {
        let id = r.calendarItemIdentifier
        let ek = EventKitService.shared
        if r.isCompleted {
            ek.setCompleted(r, false)
            return
        }
        if pendingDone.contains(id) {          // un-tick within the grace period
            pendingDone.remove(id)
            return
        }
        pendingDone.insert(id)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self, self.pendingDone.contains(id) else { return }
            ek.setCompleted(r, true)
            withAnimation(.easeOut(duration: 0.25)) { _ = self.pendingDone.remove(id) }
        }
    }

    func delete(_ r: EKReminder) {
        let id = r.calendarItemIdentifier
        pendingDone.remove(id)
        if selectedID == id { selectedID = nil }
        if editingID == id { editingID = nil }
        if draft?.id == id { draft = nil }
        if EventKitService.shared.delete(r) {
            NotchController.shared.showToast(tr("Pengingat dihapus", "Reminder deleted"), icon: "trash")
        }
    }

    /// ⌫ / Delete on the selected row. Returns true when handled.
    func deleteSelected() -> Bool {
        guard editingID == nil, draft == nil, let id = selectedID else { return false }
        let ek = EventKitService.shared
        guard let r = (ek.reminders + ek.completed).first(where: { $0.calendarItemIdentifier == id }) else { return false }
        delete(r)
        return true
    }
}

struct TasksModuleView: View {
    @ObservedObject var ek = EventKitService.shared
    @ObservedObject var ui = TasksUIState.shared
    /// Opens on "Semua": every open task, each tagged Hari ini / Terjadwal / Prioritas.
    @Local private var filter: TaskFilter = .all
    @Local private var newTitle = ""
    @FocusState private var addFocused: Bool

    private func items(_ f: TaskFilter) -> [EKReminder] {
        switch f {
        case .today: return ek.reminders.filter(EventKitService.isToday)
        case .scheduled: return ek.reminders.filter { $0.dueDateComponents != nil }
        case .all: return ek.reminders
        case .priority: return ek.reminders.filter { $0.priority > 0 }
        case .list(let id): return ek.reminders.filter { $0.calendar.calendarIdentifier == id }
        }
    }

    private func doneItems(_ f: TaskFilter) -> [EKReminder] {
        let startOfDay = Calendar.current.startOfDay(for: Date())
        switch f {
        case .today: return ek.completed.filter { ($0.completionDate ?? .distantPast) >= startOfDay }
        case .scheduled: return ek.completed.filter { $0.dueDateComponents != nil }
        case .all: return ek.completed
        case .priority: return ek.completed.filter { $0.priority > 0 }
        case .list(let id): return ek.completed.filter { $0.calendar.calendarIdentifier == id }
        }
    }

    private func title(_ f: TaskFilter) -> String {
        switch f {
        case .today: return tr("Hari Ini", "Today")
        case .scheduled: return tr("Terjadwal", "Scheduled")
        case .all: return tr("Semua", "All")
        case .priority: return tr("Prioritas", "Priority")
        case .list(let id): return ek.reminderLists.first { $0.calendarIdentifier == id }?.title ?? ""
        }
    }

    private func color(_ f: TaskFilter) -> Color {
        switch f {
        case .today: return Theme.accent
        case .scheduled: return TaskKind.scheduled.color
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
                    if ui.draft != nil {
                        ReminderEditor()
                    } else {
                        list
                    }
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

    private var targetList: EKCalendar? {
        if case .list(let id) = filter { return ek.reminderLists.first { $0.calendarIdentifier == id } }
        return nil
    }

    private func scheduleHint(_ p: QuickParse) -> String {
        let prio = p.priority != 0 ? PriorityOption.from(p.priority) : (filter == .priority ? .high : .none)
        let marks = prio == .none ? "" : "\(prio.marks) "
        guard p.isScheduled else { return marks + tr("Prioritas \(prio.title.lowercased())", "\(prio.title) priority") }
        var d = ReminderDraft()
        d.date = p.date ?? Date(); d.hasTime = p.hasTime
        let base = scheduleText(d)
        return marks + (p.repeatRule == .none ? base : "\(base) · \(p.repeatRule.title)")
    }

    /// Opens the details editor for a new reminder, prefilled from the quick-add field.
    private func openNewEditor(_ p: QuickParse) {
        var d = ReminderDraft()
        d.title = p.title
        d.listID = targetList?.calendarIdentifier
        d.repeatRule = p.repeatRule
        if let date = p.date {
            d.hasDate = true; d.hasTime = p.hasTime; d.date = date
        } else if filter == .scheduled {
            // Scheduled: start from the next full hour, with an alert.
            let cal = Calendar.current
            let next = cal.date(byAdding: .hour, value: 1, to: Date())!
            d.hasDate = true; d.hasTime = true
            d.date = cal.date(bySettingHour: cal.component(.hour, from: next), minute: 0, second: 0, of: next) ?? next
        } else if filter == .today {
            d.hasDate = true
        }
        if p.priority != 0 { d.priority = PriorityOption.from(p.priority) } else if filter == .priority { d.priority = .high }
        newTitle = ""
        ui.draft = d
    }

    private var list: some View {
        let rows = items(filter)
        let done = ui.showCompleted ? doneItems(filter) : []
        return Card(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(title(filter)).font(.system(size: 18, weight: .bold)).foregroundStyle(color(filter))
                    if filter == .all {
                        HStack(spacing: 4) {
                            ForEach([TaskKind.overdue, .today, .scheduled, .priority], id: \.self) { k in
                                let n = rows.filter { TaskKind.kinds(of: $0).contains(k) }.count
                                if n > 0 { k.legend(n) }
                            }
                        }
                        .padding(.leading, 4)
                    }
                    Spacer()
                    Text(tr("\(ek.completedToday) selesai hari ini", "\(ek.completedToday) done today"))
                        .font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { ui.showCompleted.toggle() }
                    } label: {
                        Label(ui.showCompleted ? tr("Sembunyikan selesai", "Hide completed") : tr("Tampilkan selesai", "Show completed"),
                              systemImage: ui.showCompleted ? "eye.slash" : "eye")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(color(filter))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(color(filter).opacity(0.15)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                let parsed = QuickParse.parse(newTitle)
                HStack(spacing: 8) {
                    Image(systemName: "plus.circle.fill").foregroundStyle(color(filter))
                    TextField(tr("Pengingat baru… mis. \"Rapat besok jam 3 sore\" (⌃⌥T)",
                                 "New reminder… e.g. \"Call mom tomorrow at 7pm\" (⌃⌥T)"), text: $newTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .focused($addFocused)
                        .onSubmit {
                            // In "Terjadwal" without a date in the text, ask for the date/time.
                            if filter == .scheduled, !parsed.isScheduled,
                               !newTitle.trimmingCharacters(in: .whitespaces).isEmpty {
                                openNewEditor(parsed); return
                            }
                            // Each smart list keeps what's added in it visible there, like Reminders.
                            ek.addReminder(newTitle, list: targetList, dueToday: filter == .today || filter == .scheduled,
                                           priority: filter == .priority ? .high : .none)
                            newTitle = ""
                        }
                    if parsed.isScheduled || parsed.priority != 0 || filter == .priority {
                        Label(scheduleHint(parsed), systemImage: !parsed.isScheduled ? "exclamationmark.circle" : (parsed.repeatRule == .none ? "calendar" : "repeat"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(color(filter))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Capsule().fill(color(filter).opacity(0.15)))
                            .lineLimit(1).fixedSize()
                    }
                    Button { openNewEditor(parsed) } label: {
                        Image(systemName: "calendar.badge.plus").font(.system(size: 13, weight: .semibold))
                    }
                    .buttonStyle(.plain).foregroundStyle(color(filter))
                    .help(tr("Atur tanggal, jam, pengulangan…", "Set date, time, repeat…"))
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.field))
                if rows.isEmpty && done.isEmpty {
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
                            if !done.isEmpty {
                                HStack {
                                    SectionLabel(text: tr("Selesai · \(done.count)", "Completed · \(done.count)"))
                                    Spacer()
                                }
                                .padding(.top, 10).padding(.bottom, 2)
                                ForEach(done, id: \.calendarItemIdentifier) { r in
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
}

struct ReminderRow: View {
    let reminder: EKReminder
    @ObservedObject var ui = TasksUIState.shared
    @Local private var hovering = false
    @Local private var draft = ""
    @FocusState private var editFocused: Bool

    private var id: String { reminder.calendarItemIdentifier }
    private var isDone: Bool { reminder.isCompleted || ui.pendingDone.contains(id) }
    private var isSelected: Bool { ui.selectedID == id }
    private var isEditing: Bool { ui.editingID == id }

    var body: some View {
        let color = reminder.calendar.swiftColor
        HStack(alignment: .top, spacing: 10) {
            Button { ui.toggle(reminder) } label: {
                ZStack {
                    Circle().stroke(isDone ? color : color.opacity(0.9), lineWidth: 1.6)
                    if isDone {
                        Circle().fill(color).padding(3)
                    }
                }
                .frame(width: 18, height: 18)
                .padding(5)                      // bigger target than the 18 pt ring
                .contentShape(Rectangle())       // hit-test the whole circle, not just its stroke
            }
            .buttonStyle(.plain)
            .padding(.top, -4).padding(.leading, -5).padding(.trailing, -5)
            .help(isDone ? tr("Tandai belum selesai", "Mark as not done") : tr("Tandai selesai", "Mark as done"))

            VStack(alignment: .leading, spacing: 2) {
                if isEditing {
                    TextField("", text: $draft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .focused($editFocused)
                        .onSubmit { finishEdit(save: true) }
                        .onExitCommand { finishEdit(save: false) }
                        .onAppear {
                            draft = reminder.title ?? ""
                            DispatchQueue.main.async { editFocused = true }
                        }
                        .onChange(of: editFocused) { _, focused in if !focused && isEditing { finishEdit(save: true) } }
                } else {
                    HStack(spacing: 4) {
                        let prio = PriorityOption.from(reminder.priority)
                        if prio != .none {
                            Text(prio.marks).font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.orange)
                        }
                        Text(reminder.title ?? "")
                            .font(.system(size: 13))
                            .foregroundStyle(isDone ? Theme.secondary : .white)
                            .strikethrough(isDone, color: Theme.secondary)
                            .lineLimit(1)
                    }
                }
                if let notes = reminder.notes, !notes.isEmpty, !isEditing {
                    Text(notes.replacingOccurrences(of: "\n", with: " "))
                        .font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                if let due = EventKitService.dueDate(reminder) {
                    let hasTime = reminder.dueDateComponents?.hour != nil
                    let overdue = !isDone && (hasTime ? due < Date() : due < Calendar.current.startOfDay(for: Date()))
                    HStack(spacing: 4) {
                        Text(dueText(due))
                        if let rep = RepeatOption.label(reminder.recurrenceRules) {
                            Image(systemName: "repeat").font(.system(size: 9, weight: .bold))
                            Text(rep)
                        }
                        if reminder.hasAlarms { Image(systemName: "bell.fill").font(.system(size: 8.5)) }
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(overdue ? Theme.red : Theme.secondary)
                }
            }
            Spacer(minLength: 6)
            if hovering || isSelected {
                Button { ui.draft = ReminderDraft(reminder) } label: {
                    Image(systemName: "info.circle")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(color)
                        .frame(width: 24, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(tr("Detail: tanggal, jam, ulangi, catatan…", "Details: date, time, repeat, notes…"))
                Button { ui.delete(reminder) } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.red)
                        .frame(width: 24, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(tr("Hapus", "Delete"))
            }
            if !isDone {
                ForEach(TaskKind.kinds(of: reminder), id: \.self) { $0.badge }
            }
            Text(reminder.calendar.title).font(.system(size: 10.5)).foregroundStyle(color.opacity(0.8))
                .lineLimit(1).frame(maxWidth: 90, alignment: .trailing)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 7).fill(isSelected ? Color.white.opacity(0.08) : .clear))
        .opacity(isDone && !reminder.isCompleted ? 0.6 : 1)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { startEdit() }
        .onTapGesture { ui.selectedID = isSelected ? nil : id }
        .contextMenu {
            Button(isDone ? tr("Tandai belum selesai", "Mark as Not Done") : tr("Tandai selesai", "Mark as Done")) { ui.toggle(reminder) }
            Button(tr("Detail…", "Details…")) { ui.draft = ReminderDraft(reminder) }
            Button(tr("Ubah nama", "Rename")) { startEdit() }
            Menu(tr("Tenggat", "Due date")) {
                Button(tr("Hari ini", "Today")) { EventKitService.shared.setDue(reminder, days: 0) }
                Button(tr("Besok", "Tomorrow")) { EventKitService.shared.setDue(reminder, days: 1) }
                Button(tr("Minggu depan", "Next week")) { EventKitService.shared.setDue(reminder, days: 7) }
                Button(tr("Atur tanggal & jam…", "Set date & time…")) { ui.draft = ReminderDraft(reminder) }
                Divider()
                Button(tr("Tanpa tenggat", "No due date")) { EventKitService.shared.setDue(reminder, days: nil) }
            }
            Button(reminder.priority > 0 ? tr("Hapus prioritas", "Remove priority") : tr("Tandai penting", "Mark as important")) {
                EventKitService.shared.togglePriority(reminder)
            }
            Divider()
            Button(tr("Hapus", "Delete"), role: .destructive) { ui.delete(reminder) }
        }
    }

    private func startEdit() {
        ui.selectedID = id
        ui.editingID = id
    }

    private func finishEdit(save: Bool) {
        guard isEditing else { return }
        if save, draft != reminder.title { EventKitService.shared.rename(reminder, to: draft) }
        ui.editingID = nil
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

/// What kind of task a row is, shown as small coloured tags (same colours as the tiles):
/// Terlambat (red), Hari ini (blue), Terjadwal (red outline), Prioritas (orange).
/// A task without a date or priority gets no tag ("normal").
enum TaskKind: Hashable {
    case overdue, today, scheduled, priority

    static func kinds(of r: EKReminder) -> [TaskKind] {
        var out: [TaskKind] = []
        if let due = EventKitService.dueDate(r) {
            let cal = Calendar.current
            let hasTime = r.dueDateComponents?.hour != nil
            if hasTime ? due < Date() : due < cal.startOfDay(for: Date()) { out.append(.overdue) }
            else if cal.isDateInToday(due) { out.append(.today) }
            else { out.append(.scheduled) }
        }
        if r.priority > 0 { out.append(.priority) }
        return out
    }

    var title: String {
        switch self {
        case .overdue: return tr("Terlambat", "Overdue")
        case .today: return tr("Hari ini", "Today")
        case .scheduled: return tr("Terjadwal", "Scheduled")
        case .priority: return tr("Prioritas", "Priority")
        }
    }

    var icon: String {
        switch self {
        case .overdue: return "exclamationmark.circle.fill"
        case .today: return "calendar.circle.fill"
        case .scheduled: return "calendar.badge.clock"
        case .priority: return "flag.fill"
        }
    }

    var color: Color {
        switch self {
        case .overdue: return Theme.red
        case .today: return Theme.accent
        case .scheduled: return Color(red: 0.75, green: 0.35, blue: 0.95)
        case .priority: return Theme.orange
        }
    }

    var badge: some View {
        Label(title, systemImage: icon)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.16)))
            .lineLimit(1).fixedSize()
    }

    func legend(_ n: Int) -> some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text("\(title) \(n)").font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.secondary)
        }
        .padding(.horizontal, 5).padding(.vertical, 2)
        .background(Capsule().fill(Color.white.opacity(0.05)))
        .fixedSize()
    }
}
