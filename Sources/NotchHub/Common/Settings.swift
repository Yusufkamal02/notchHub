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
    @Published var pasteMode: PasteMode {
        didSet { UserDefaults.standard.set(pasteMode.rawValue, forKey: "pasteMode") }
    }

    private init() {
        let d = UserDefaults.standard
        language = AppLanguage(rawValue: d.string(forKey: "language") ?? "") ?? .id
        openOnHover = d.object(forKey: "openOnHover") as? Bool ?? true
        pasteMode = PasteMode(rawValue: d.string(forKey: "pasteMode") ?? "") ?? .sequential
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
