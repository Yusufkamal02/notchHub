import EventKit
import SwiftUI

/// Reminder details, like the ⓘ panel in Reminders: title, notes, URL, date, time
/// (with an alert), repeat, list and priority. Shown in place of the task list.
struct ReminderEditor: View {
    @ObservedObject var ek = EventKitService.shared
    @ObservedObject var ui = TasksUIState.shared
    @FocusState private var titleFocused: Bool

    private var binding: Binding<ReminderDraft> {
        Binding(get: { ui.draft ?? ReminderDraft() }, set: { new in
            // A focused text field commits its text when the editor closes (Cancel, Save,
            // Esc). Without this guard that late write brought a closed editor back.
            guard let cur = ui.draft, cur.id == new.id else { return }
            ui.draft = new
        })
    }

    private var isNew: Bool { ui.draft?.id == nil }

    private var listColor: Color {
        ek.reminderLists.first { $0.calendarIdentifier == ui.draft?.listID }?.swiftColor
            ?? ek.store.defaultCalendarForNewReminders()?.swiftColor ?? Theme.accent
    }

    /// Ends any text editing first, so a focused field commits into the draft that is
    /// still open, then closes the editor.
    private func closeEditor() {
        NotchController.shared.panel?.makeFirstResponder(nil)
        ui.draft = nil
    }

    var body: some View {
        let d = binding
        Card(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button { closeEditor() } label: {
                        Label(tr("Batal", "Cancel"), systemImage: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.vertical, 4).padding(.trailing, 8).contentShape(Rectangle())
                    .buttonStyle(.plain).foregroundStyle(listColor)
                    Spacer()
                    Text(isNew ? tr("Pengingat Baru", "New Reminder") : tr("Detail", "Details"))
                        .font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                    Spacer()
                    if !isNew, let id = ui.draft?.id, let r = ek.reminder(id: id) {
                        Button { ui.draft = nil; ui.delete(r) } label: { Image(systemName: "trash") }
                            .buttonStyle(.plain).foregroundStyle(Theme.red).help(tr("Hapus", "Delete"))
                    }
                    Button(tr("Simpan", "Save")) { save() }
                        .buttonStyle(PillButtonStyle(fill: listColor, foreground: .white, bold: true))
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(d.wrappedValue.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 6) {
                        FieldBox(placeholder: tr("Judul", "Title"), text: d.title, size: 14, weight: .semibold, height: 30)
                            .focused($titleFocused)
                            .onSubmit { save() }
                        NotesBox(placeholder: tr("Catatan", "Notes"), text: d.notes)
                        FieldBox(placeholder: "URL", text: d.url, size: 12.5)
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 2) {
                        FormRow(icon: "calendar", color: Theme.red, label: tr("Tanggal", "Date")) {
                            if d.wrappedValue.hasDate {
                                DatePicker("", selection: d.date, displayedComponents: .date)
                                    .labelsHidden().datePickerStyle(.stepperField).fixedSize()
                            }
                            Toggle("", isOn: Binding(get: { d.wrappedValue.hasDate }, set: { on in
                                d.wrappedValue.hasDate = on
                                if !on { d.wrappedValue.hasTime = false; d.wrappedValue.repeatRule = .none }
                            }))
                            .labelsHidden().toggleStyle(.switch).controlSize(.mini)
                        }
                        FormRow(icon: "clock", color: Theme.accent, label: tr("Jam", "Time")) {
                            if d.wrappedValue.hasTime {
                                DatePicker("", selection: d.date, displayedComponents: .hourAndMinute)
                                    .labelsHidden().datePickerStyle(.stepperField).fixedSize()
                            }
                            Toggle("", isOn: Binding(get: { d.wrappedValue.hasTime }, set: { on in
                                d.wrappedValue.hasTime = on
                                if on {
                                    d.wrappedValue.hasDate = true
                                    // Fresh time: the next full hour, like Reminders.
                                    let cal = Calendar.current
                                    let h = cal.component(.hour, from: Date()) + 1
                                    if h < 24 { d.wrappedValue.date = cal.date(bySettingHour: h, minute: 0, second: 0, of: d.wrappedValue.date) ?? d.wrappedValue.date }
                                }
                            }))
                            .labelsHidden().toggleStyle(.switch).controlSize(.mini)
                        }
                        FormRow(icon: "repeat", color: Color(white: 0.45), label: tr("Ulangi", "Repeat")) {
                            Picker("", selection: Binding(get: { d.wrappedValue.repeatRule }, set: { v in
                                d.wrappedValue.repeatRule = v
                                if v != .none { d.wrappedValue.hasDate = true }
                            })) {
                                ForEach(RepeatOption.choices + (d.wrappedValue.repeatRule == .custom ? [.custom] : [])) { Text($0.title).tag($0) }
                            }
                            .labelsHidden().fixedSize()
                        }
                        FormRow(icon: "list.bullet", color: listColor, label: tr("Daftar", "List")) {
                            Picker("", selection: Binding(get: { d.wrappedValue.listID ?? ek.store.defaultCalendarForNewReminders()?.calendarIdentifier ?? "" },
                                                          set: { d.wrappedValue.listID = $0 })) {
                                ForEach(ek.reminderLists.filter(\.allowsContentModifications), id: \.calendarIdentifier) { c in
                                    Text(c.title).tag(c.calendarIdentifier)
                                }
                            }
                            .labelsHidden().fixedSize()
                        }
                        FormRow(icon: "exclamationmark", color: Theme.orange, label: tr("Prioritas", "Priority")) {
                            Picker("", selection: d.priority) {
                                ForEach(PriorityOption.allCases) { Text($0.title).tag($0) }
                            }
                            .labelsHidden().fixedSize()
                        }
                        if d.wrappedValue.hasTime {
                            Text(tr("Notifikasi muncul tepat di jam ini.", "You'll get an alert at this time."))
                                .font(.system(size: 10.5)).foregroundStyle(Theme.secondary)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                    .frame(width: 300)
                }
            }
        }
        .onAppear { if isNew { DispatchQueue.main.async { titleFocused = true } } }
        .onExitCommand { closeEditor() }
    }

    private func save() {
        guard let d = ui.draft else { return }
        if ek.saveReminder(d) != nil {
            ui.draft = nil
            if d.hasTime || d.hasDate {
                NotchController.shared.showToast(tr("Dijadwalkan: ", "Scheduled: ") + scheduleText(d), icon: "bell")
            }
        }
    }
}

/// "Besok, 15.00" — used by the editor's toast and the quick-add confirmation.
func scheduleText(_ d: ReminderDraft) -> String {
    let cal = Calendar.current
    let day: String
    if cal.isDateInToday(d.date) { day = tr("Hari ini", "Today") }
    else if cal.isDateInTomorrow(d.date) { day = tr("Besok", "Tomorrow") }
    else { day = d.date.formatted("EEEdMMM") }
    return d.hasTime ? "\(day), \(d.date.formatted("HHmm"))" : day
}
