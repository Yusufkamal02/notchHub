import SwiftUI

enum NotchMode: Equatable {
    case collapsed, expanded, toast
}

enum Module: String, CaseIterable, Identifiable {
    case dashboard, rak, media, pomodoro, calendar, tasks, notes, dayprogress, screentime, health, weather, shortcuts, settings

    var id: String { rawValue }

    var title: String { L.t("module.\(rawValue)") }

    var icon: String {
        switch self {
        case .dashboard: return "square.grid.2x2"
        case .rak: return "tray.full"
        case .media: return "music.note"
        case .pomodoro: return "timer"
        case .calendar: return "calendar"
        case .tasks: return "checklist"
        case .notes: return "note.text"
        case .dayprogress: return "circle.lefthalf.filled"
        case .screentime: return "hourglass"
        case .health: return "heart"
        case .weather: return "cloud.sun"
        case .shortcuts: return "bolt"
        case .settings: return "gearshape"
        }
    }

    /// Expanded height of the notch for this module.
    var height: CGFloat {
        switch self {
        case .rak: return 440
        case .media: return 330
        case .settings: return 300
        default: return 260
        }
    }
}

/// UI state of the notch, observed by the SwiftUI views.
final class NotchModel: ObservableObject {
    @Published var mode: NotchMode = .collapsed
    @Published var module: Module = .rak
    @Published var toastText: String = ""
    @Published var toastIcon: String = "doc.on.clipboard"
    @Published var dropTargeted = false

    /// Physical notch size of the built-in display (or a pill fallback).
    @Published var notchSize = CGSize(width: 200, height: 32)
    @Published var hasNotch = false
    /// Whether the collapsed shape shows live-activity wings.
    @Published var liveActivity = false

    static let expandedWidth: CGFloat = 1040
    static let wingWidth: CGFloat = 64

    var collapsedSize: CGSize {
        liveActivity
            ? CGSize(width: notchSize.width + Self.wingWidth * 2, height: notchSize.height)
            : notchSize
    }

    var toastSize: CGSize {
        CGSize(width: max(460, notchSize.width + 200), height: max(52, notchSize.height + 30))
    }

    var expandedSize: CGSize { CGSize(width: Self.expandedWidth, height: module.height) }

    var currentSize: CGSize {
        switch mode {
        case .collapsed: return collapsedSize
        case .expanded: return expandedSize
        case .toast: return toastSize
        }
    }

    var cornerRadius: CGFloat {
        switch mode {
        case .collapsed: return 16
        case .toast: return 18
        case .expanded: return 36
        }
    }
}
