import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable {
    case id, en
    var id: String { rawValue }
    var label: String { self == .id ? "Bahasa Indonesia" : "English" }
}

/// User preferences, persisted in UserDefaults.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var language: AppLanguage {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: "language") }
    }
    @Published var openOnHover: Bool {
        didSet { UserDefaults.standard.set(openOnHover, forKey: "openOnHover") }
    }
    /// How the closed notch pill behaves (see PillMode).
    @Published var pillMode: PillMode {
        didSet {
            UserDefaults.standard.set(pillMode.rawValue, forKey: "pillMode")
            DispatchQueue.main.async { NotchController.shared.updatePill(); NotchController.shared.relocate(force: true) }
        }
    }
    /// Which display the notch is on.
    @Published var displayMode: DisplayMode {
        didSet {
            UserDefaults.standard.set(displayMode.rawValue, forKey: "displayMode")
            DispatchQueue.main.async { NotchController.shared.relocate(force: true) }
        }
    }
    @Published var pasteMode: PasteMode {
        didSet { UserDefaults.standard.set(pasteMode.rawValue, forKey: "pasteMode") }
    }

    /// Work day, in minutes since midnight.
    @Published var workStart: Int { didSet { UserDefaults.standard.set(workStart, forKey: "workStart") } }
    @Published var workEnd: Int { didSet { UserDefaults.standard.set(workEnd, forKey: "workEnd") } }
    @Published var bedtime: Int { didSet { UserDefaults.standard.set(bedtime, forKey: "bedtime") } }
    @Published var weatherCity: String { didSet { UserDefaults.standard.set(weatherCity, forKey: "weatherCity") } }
    @Published var hiddenModules: Set<String> {
        didSet { UserDefaults.standard.set(Array(hiddenModules), forKey: "hiddenModules") }
    }
    @Published var pomodoroFocus: Int { didSet { UserDefaults.standard.set(pomodoroFocus, forKey: "pomodoroFocus") } }
    @Published var pomodoroShort: Int { didSet { UserDefaults.standard.set(pomodoroShort, forKey: "pomodoroShort") } }
    @Published var pomodoroLong: Int { didSet { UserDefaults.standard.set(pomodoroLong, forKey: "pomodoroLong") } }

    private init() {
        let d = UserDefaults.standard
        language = AppLanguage(rawValue: d.string(forKey: "language") ?? "") ?? .id
        openOnHover = d.object(forKey: "openOnHover") as? Bool ?? true
        pillMode = PillMode(rawValue: d.string(forKey: "pillMode") ?? "") ?? .auto
        displayMode = DisplayMode(rawValue: d.string(forKey: "displayMode") ?? "") ?? .followCursor
        pasteMode = PasteMode(rawValue: d.string(forKey: "pasteMode") ?? "") ?? .sequential
        workStart = d.object(forKey: "workStart") as? Int ?? 9 * 60
        workEnd = d.object(forKey: "workEnd") as? Int ?? 18 * 60
        bedtime = d.object(forKey: "bedtime") as? Int ?? 23 * 60
        weatherCity = d.string(forKey: "weatherCity") ?? "Jakarta"
        hiddenModules = Set(d.stringArray(forKey: "hiddenModules") ?? [])
        pomodoroFocus = d.object(forKey: "pomodoroFocus") as? Int ?? 25
        pomodoroShort = d.object(forKey: "pomodoroShort") as? Int ?? 5
        pomodoroLong = d.object(forKey: "pomodoroLong") as? Int ?? 15
    }

    var visibleModules: [Module] {
        Module.allCases.filter { $0 == .settings || !hiddenModules.contains($0.rawValue) }
    }
}

enum PasteMode: String, CaseIterable, Identifiable {
    case sequential, joined, queue
    var id: String { rawValue }
    var titleKey: String {
        switch self {
        case .sequential: return "paste.sequential"
        case .joined: return "paste.joined"
        case .queue: return "paste.queue"
        }
    }
}

/// Closed notch pill: auto hides it in full screen (and slims it when idle on a Mac
/// without a notch), always keeps the classic pill, hidden shows it only while the
/// cursor is in the hot zone at the top centre.
enum PillMode: String, CaseIterable, Identifiable {
    case auto, always, hidden
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return tr("Otomatis", "Automatic")
        case .always: return tr("Selalu tampil", "Always show")
        case .hidden: return tr("Sembunyikan", "Hide")
        }
    }
}

enum DisplayMode: String, CaseIterable, Identifiable {
    case followCursor, main, builtin, all
    var id: String { rawValue }
    var title: String {
        switch self {
        case .followCursor: return tr("Ikuti kursor", "Follow cursor")
        case .main: return tr("Layar utama", "Main display")
        case .builtin: return tr("Layar MacBook", "MacBook display")
        case .all: return tr("Semua layar", "All displays")
        }
    }
}
