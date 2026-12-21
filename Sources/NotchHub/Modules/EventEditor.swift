import EventKit
import SwiftUI

final class CalendarUIState: ObservableObject {
    static let shared = CalendarUIState()
    /// Event open in the editor (nil = the agenda is shown).
    @Published var draft: EventDraft?
    /// Week view instead of month grid + agenda (remembered).
    @Published var weekMode = UserDefaults.standard.bool(forKey: "calendarWeekMode") {
        didSet { UserDefaults.standard.set(weekMode, forKey: "calendarWeekMode") }
    }
    /// Any day in the week shown by the week view.
    @Published var weekStart = Date()
}

/// New / edit event, like Calendar's event popover: title, location, all-day, start,
/// end, repeat, calendar, alert, URL and notes.
struct EventEditor: View {
    @ObservedObject var ek = EventKitService.shared
    @ObservedObject var ui = CalendarUIState.shared
    @FocusState private var titleFocused: Bool

    private var binding: Binding<EventDraft> {
        Binding(get: { ui.draft ?? EventDraft(day: Date()) }, set: { new in
            // A focused text field commits its text when the editor closes (Cancel, Save,
            // Esc). Without this guard that late write brought a closed editor back.
            guard let cur = ui.draft, cur.event === new.event else { return }
            ui.draft = new
        })
    }

    private var isNew: Bool { ui.draft?.event == nil }
    private var readOnly: Bool { !(ui.draft?.event?.calendar?.allowsContentModifications ?? true) }

    private var calColor: Color {
        ek.store.calendar(withIdentifier: ui.draft?.calendarID ?? "")?.swiftColor ?? Theme.red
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
                HStack(spacing: 10) {
                    Button { closeEditor() } label: {
                        Label(tr("Batal", "Cancel"), systemImage: "chevron.left").font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.vertical, 4).padding(.trailing, 8).contentShape(Rectangle())
                    .buttonStyle(.plain).foregroundStyle(calColor)
                    Spacer()
                    Text(isNew ? tr("Acara Baru", "New Event") : (readOnly ? tr("Acara (hanya baca)", "Event (read-only)") : tr("Ubah Acara", "Edit Event")))
                        .font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                    Spacer()
                    if let ev = ui.draft?.event, !readOnly {
                        if d.wrappedValue.isRecurring {
                            Menu {
                                Button(tr("Hapus acara ini saja", "Delete This Event Only")) { delete(ev, future: false) }
                                Button(tr("Hapus semua acara berikutnya", "Delete All Future Events")) { delete(ev, future: true) }
                            } label: { Image(systemName: "trash") }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().foregroundStyle(Theme.red)
                        } else {
                            Button { delete(ev, future: false) } label: { Image(systemName: "trash") }
                                .buttonStyle(.plain).foregroundStyle(Theme.red).help(tr("Hapus", "Delete"))
                        }
                    }
                    if !readOnly {
                        if d.wrappedValue.isRecurring {
                            Menu(tr("Simpan", "Save")) {
                                Button(tr("Simpan untuk acara ini saja", "Save for This Event Only")) { save(future: false) }
                                Button(tr("Simpan untuk acara berikutnya", "Save for Future Events")) { save(future: true) }
                            }
                            .menuStyle(.borderlessButton).fixedSize()
                            .font(.system(size: 12.5, weight: .semibold))
                            .padding(.horizontal, 12).frame(height: 28)
                            .background(Capsule().fill(calColor))
                        } else {
                            Button(tr("Simpan", "Save")) { save(future: false) }
                                .buttonStyle(PillButtonStyle(fill: calColor, foreground: .white, bold: true))
                                .keyboardShortcut(.return, modifiers: .command)
                        }
                    }
                }
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 6) {
                        FieldBox(placeholder: tr("Judul acara", "Event title"), text: d.title, size: 14, weight: .semibold, height: 30)
                            .focused($titleFocused)
                            .onSubmit { if !d.wrappedValue.isRecurring { save(future: false) } }
                        FieldBox(placeholder: tr("Lokasi atau tautan rapat", "Location or video call"), text: d.location, size: 12.5)
                        NotesBox(placeholder: tr("Catatan", "Notes"), text: d.notes)
                        FieldBox(placeholder: "URL", text: d.url, size: 12.5)
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 2) {
                        FormRow(icon: "sun.max", color: Theme.orange, label: tr("Sepanjang hari", "All-day")) {
                            Toggle("", isOn: d.allDay).labelsHidden().toggleStyle(.switch).controlSize(.mini)
                        }
                        FormRow(icon: "play.fill", color: Theme.spotify, label: tr("Mulai", "Starts")) {
                            DatePicker("", selection: Binding(get: { d.wrappedValue.start }, set: { v in
                                // Moving the start keeps the length, like Calendar.
                                let len = d.wrappedValue.end.timeIntervalSince(d.wrappedValue.start)
                                d.wrappedValue.start = v
                                d.wrappedValue.end = v.addingTimeInterval(max(len, 0))
                            }), displayedComponents: d.wrappedValue.allDay ? [.date] : [.date, .hourAndMinute])
                            .labelsHidden().datePickerStyle(.stepperField).fixedSize()
                        }
                        FormRow(icon: "stop.fill", color: Theme.red, label: tr("Selesai", "Ends")) {
                            DatePicker("", selection: d.end, in: d.wrappedValue.start...,
                                       displayedComponents: d.wrappedValue.allDay ? [.date] : [.date, .hourAndMinute])
                            .labelsHidden().datePickerStyle(.stepperField).fixedSize()
                        }
                        FormRow(icon: "repeat", color: Color(white: 0.45), label: tr("Ulangi", "Repeat")) {
                            Picker("", selection: d.repeatRule) {
                                ForEach(RepeatOption.choices + (d.wrappedValue.repeatRule == .custom ? [.custom] : [])) { Text($0.title).tag($0) }
                            }
                            .labelsHidden().fixedSize()
                        }
                        FormRow(icon: "calendar", color: calColor, label: tr("Kalender", "Calendar")) {
                            Picker("", selection: Binding(get: { d.wrappedValue.calendarID ?? "" }, set: { d.wrappedValue.calendarID = $0 })) {
                                ForEach(ek.writableEventCalendars, id: \.calendarIdentifier) { c in
                                    Text(c.title).tag(c.calendarIdentifier)
                                }
                                if readOnly, let c = ui.draft?.event?.calendar { Text(c.title).tag(c.calendarIdentifier) }
                            }
                            .labelsHidden().fixedSize()
                        }
                        FormRow(icon: "bell.fill", color: Theme.accent, label: tr("Notifikasi", "Alert")) {
                            Picker("", selection: d.alert) {
                                ForEach(AlertOption.allCases) { Text($0.title).tag($0) }
                            }
                            .labelsHidden().fixedSize()
                        }
                    }
                    .frame(width: 330)
                }
                .disabled(readOnly)
            }
        }
        .onAppear { if isNew { DispatchQueue.main.async { titleFocused = true } } }
    }

    private func save(future: Bool) {
        guard let d = ui.draft else { return }
        if ek.saveEvent(d, future: future) { ui.draft = nil }
    }

    private func delete(_ ev: EKEvent, future: Bool) {
        if ek.deleteEvent(ev, future: future) { ui.draft = nil }
    }
}
