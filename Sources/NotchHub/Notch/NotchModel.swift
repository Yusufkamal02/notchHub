import SwiftUI

enum NotchMode: Equatable {
    case collapsed, expanded, toast
}

enum Module: String, CaseIterable, Identifiable {
    case dashboard, rak, media, pomodoro, calendar, tasks, notes, dayprogress, screentime, health, weather, shortcuts, settings

    var id: String { rawValue }

    var title: String { L.t("module.\(rawValue)") }

    /// Header subtitle: where the data comes from.
    var subtitle: String {
        switch self {
        case .dashboard: return tr("Ringkasan semua modul", "Everything at a glance")
        case .rak: return ""
        case .media: return ""
        case .pomodoro: return tr("Timer fokus bawaan NotchHub", "Built-in focus timer")
        case .calendar: return tr("Dari app Kalender", "From the Calendar app")
        case .tasks: return tr("Dari app Pengingat", "From the Reminders app")
        case .notes: return tr("Dari app Catatan", "From the Notes app")
        case .dayprogress: return tr("Hari ini, jam kerja & waktu tidur", "Today, work hours & bedtime")
        case .screentime: return tr("Dicatat oleh NotchHub di Mac ini", "Tracked by NotchHub on this Mac")
        case .health: return tr("Dari app Kesehatan iPhone via iCloud Drive", "From iPhone Health via iCloud Drive")
        case .weather: return tr("Open-Meteo", "Open-Meteo")
        case .shortcuts: return tr("Semua pintasan keyboard NotchHub", "All NotchHub keyboard shortcuts")
        case .settings: return "NotchHub"
        }
    }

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
        case .dashboard: return 400
        case .rak: return 440
        case .media: return 330
        case .pomodoro: return 336
        case .calendar: return 372
        case .tasks: return 380
        case .notes: return 344
        case .dayprogress: return 292
        case .screentime: return 346
        case .health: return 292
        case .weather: return 312
        case .shortcuts: return 306
        case .settings: return 354
        }
    }
}

enum PillStyle: Equatable {
    /// Classic pill (or the physical notch), clickable.
    case full
    /// Thin bar at the top centre, click-through.
    case slim
    /// Not drawn at all, click-through; only the hot zone reveals it.
    case hidden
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
    /// How the closed pill is drawn right now (set by NotchController.updatePill).
    @Published var pillStyle: PillStyle = .full
    /// Whether the collapsed shape shows live-activity wings.
    @Published var liveActivity = false

    static let expandedWidth: CGFloat = 1040
    static let headerHeight: CGFloat = 44
    /// Room below the header for a module's content.
    func contentHeight(for m: Module) -> CGFloat { m.height - (notchSize.height + 2) - Self.headerHeight }
    static let wingWidth: CGFloat = 84

    // Floating dock under the open notch.
    static let dockHeight: CGFloat = 46
    static let dockGap: CGFloat = 10
    static let dockIconWidth: CGFloat = 40
    static let dockSpacing: CGFloat = 4
    static let dockPadding: CGFloat = 8
    static func dockWidth(count: Int) -> CGFloat {
        CGFloat(count) * dockIconWidth + CGFloat(max(0, count - 1)) * dockSpacing + dockPadding * 2
    }
    var dockSize: CGSize { CGSize(width: Self.dockWidth(count: AppSettings.shared.visibleModules.count), height: Self.dockHeight) }

    var collapsedSize: CGSize {
        if pillStyle != .full {
            return CGSize(width: (notchSize.width * 0.6).rounded(), height: 5)
        }
        return liveActivity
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
        case .collapsed: return pillStyle == .full ? 16 : 2.5
        case .toast: return 18
        case .expanded: return 36
        }
    }
}
