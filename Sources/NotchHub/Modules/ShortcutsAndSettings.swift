import EventKit
import ServiceManagement
import SwiftUI

// MARK: - Pintasan (keyboard shortcuts)

struct ShortcutsView: View {
    /// ⌃⌥1…4 open a module; everything else is a general shortcut.
    private var entries: [(String, String)] { HotKeyCenter.shared.entries.map { ($0.keys, $0.title()) } }
    private var general: [(String, String)] { entries.filter { !($0.0.last?.isNumber ?? false) } }
    private var modules: [(String, String)] { entries.filter { $0.0.last?.isNumber ?? false } }

    private var inNotch: [(String, String)] {
        [("Esc", tr("Tutup notch", "Close the notch")),
         ("↩", tr("Tempel (di Rak)", "Paste (in Shelf)")),
         ("⌫", tr("Hapus tugas terpilih", "Delete selected task")),
         (tr("Klik", "Click"), tr("Pilih kartu Rak · nomor = urutan", "Select Shelf card · number = order")),
         (tr("Seret", "Drag"), tr("Kartu Rak ke app lain / file ke notch", "Shelf card to apps / files onto notch")),
         (tr("Arahkan", "Hover"), tr("Buka notch (bisa dimatikan)", "Open the notch (can be turned off)"))]
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            column(tr("Global (di app mana pun)", "Global (in any app)"), general).frame(maxWidth: .infinity)
            column(tr("Buka modul", "Open a module"), modules).frame(width: 250)
            column(tr("Di dalam notch", "Inside the notch"), inNotch).frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 16)
    }

    private func column(_ title: String, _ rows: [(String, String)]) -> some View {
        Card(padding: 12) {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: title)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    HStack(spacing: 10) {
                        Text(r.0)
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .frame(width: 66, height: 20)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.cardRaised))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.12)))
                        Text(r.1).font(.system(size: 12)).foregroundStyle(.white.opacity(0.9))
                            .lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 0)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

// MARK: - Pengaturan

struct SettingsModuleView: View {
    @EnvironmentObject var settings: AppSettings
    @ObservedObject var ek = EventKitService.shared
    @Local private var axTrusted = Accessibility.isTrusted
    @Local private var loginOn = SMAppService.mainApp.status == .enabled
    @Local private var cityDraft = AppSettings.shared.weatherCity

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            general.frame(width: 330)
            modules
            permissions.frame(width: 300)
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 16)
        .onReceive(Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()) { _ in
            axTrusted = Accessibility.isTrusted
            ek.reload()
        }
    }

    private var general: some View {
        Card(padding: 12) {
            VStack(alignment: .leading, spacing: 7) {
                SectionLabel(text: tr("Umum", "General"))
                Picker("", selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { Text($0 == .id ? "Indonesia" : "English").tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.small)
                toggleRow(L.t("settings.hover"), $settings.openOnHover)
                HStack {
                    Text(tr("Tampilkan di layar", "Show on display")).font(.system(size: 12)).foregroundStyle(.white)
                    Spacer()
                    Picker("", selection: $settings.displayMode) {
                        ForEach(DisplayMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu).labelsHidden().controlSize(.small).fixedSize()
                }
                HStack {
                    Text(tr("Pil notch saat tertutup", "Closed notch pill")).font(.system(size: 12)).foregroundStyle(.white)
                    Spacer()
                    Picker("", selection: $settings.pillMode) {
                        ForEach(PillMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu).labelsHidden().controlSize(.small).fixedSize()
                }
                .help(tr("Otomatis: disembunyikan saat app layar penuh, menipis saat tidak dipakai. Arahkan kursor ke tengah atas layar untuk memunculkannya.",
                         "Automatic: hidden while an app is full screen, slim when idle. Move the cursor to the top centre of the screen to reveal it."))
                toggleRow(tr("Buka saat login", "Open at login"), Binding(get: { loginOn }, set: { on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    } catch {
                        NotchController.shared.showToast(tr("Gagal: pindahkan app ke /Applications dulu", "Failed: move the app to /Applications first"),
                                                         icon: "exclamationmark.triangle")
                    }
                    loginOn = SMAppService.mainApp.status == .enabled
                }))
                timeRow(tr("Mulai kerja", "Work starts"), $settings.workStart)
                timeRow(tr("Selesai kerja", "Work ends"), $settings.workEnd)
                timeRow(tr("Waktu tidur", "Bedtime"), $settings.bedtime)
                HStack {
                    Text(tr("Kota cuaca", "Weather city")).font(.system(size: 12)).foregroundStyle(.white)
                    Spacer()
                    TextField("Jakarta", text: $cityDraft)
                        .textFieldStyle(.plain).font(.system(size: 12)).multilineTextAlignment(.trailing)
                        .frame(width: 130)
                        .onSubmit {
                            settings.weatherCity = cityDraft
                            WeatherService.shared.refresh(force: true)
                        }
                }
            }
        }
    }

    private var modules: some View {
        Card(padding: 12) {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: tr("Modul di bilah tab", "Modules in tab bar"))
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 5) {
                    ForEach(Module.allCases.filter { $0 != .settings }) { m in
                        Toggle(isOn: Binding(get: { !settings.hiddenModules.contains(m.rawValue) },
                                             set: { on in
                                                 if on { settings.hiddenModules.remove(m.rawValue) }
                                                 else { settings.hiddenModules.insert(m.rawValue) }
                                             })) {
                            Label(m.title, systemImage: m.icon).font(.system(size: 12)).foregroundStyle(.white)
                        }
                        .toggleStyle(.checkbox)
                    }
                }
            }
        }
    }

    private var permissions: some View {
        Card(padding: 12) {
            VStack(alignment: .leading, spacing: 7) {
                SectionLabel(text: tr("Izin", "Permissions"))
                permRow(tr("Aksesibilitas", "Accessibility"), axTrusted) { Accessibility.requestAndOpenSettings() }
                permRow(tr("Kalender", "Calendar"), ek.hasEvents) { ek.requestEvents() }
                permRow(tr("Pengingat", "Reminders"), ek.hasReminders) { ek.requestReminders() }
                permRow(tr("Otomasi (Catatan, Music)", "Automation (Notes, Music)"), nil) { openSystemSettings("Privacy_Automation") }
                permRow(tr("Lokasi (cuaca)", "Location (weather)"), nil) { openSystemSettings("Privacy_LocationServices") }
            }
        }
    }

    private func toggleRow(_ title: String, _ binding: Binding<Bool>) -> some View {
        HStack {
            Text(title).font(.system(size: 12)).foregroundStyle(.white)
            Spacer()
            Toggle("", isOn: binding).toggleStyle(.switch).controlSize(.mini).labelsHidden()
        }
    }

    private func timeRow(_ title: String, _ value: Binding<Int>) -> some View {
        HStack {
            Text(title).font(.system(size: 12)).foregroundStyle(.white)
            Spacer()
            Text(minutesToClock(value.wrappedValue)).font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(Theme.accent)
            Stepper("", value: value, in: 0...(24 * 60 - 30), step: 30).labelsHidden().controlSize(.mini)
        }
    }

    /// granted == nil: status can't be read (Automation / Location) — show a button only.
    private func permRow(_ title: String, _ granted: Bool?, action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Circle().fill(granted == nil ? Theme.tertiary : (granted! ? Theme.spotify : Theme.orange)).frame(width: 8, height: 8)
            Text(title).font(.system(size: 12)).foregroundStyle(.white).lineLimit(1)
            Spacer()
            if granted != true {
                Button(granted == nil ? tr("Atur", "Manage") : L.t("ax.button"), action: action)
                    .buttonStyle(.plain).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.accent)
            } else {
                Text(tr("Aktif", "On")).font(.system(size: 11.5)).foregroundStyle(Theme.spotify)
            }
        }
        .frame(height: 22)
    }
}
