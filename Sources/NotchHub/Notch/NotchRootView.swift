import SwiftUI
import UniformTypeIdentifiers

struct NotchRootView: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let size = model.currentSize
        VStack(spacing: NotchModel.dockGap) {
            shape(size: size)
            if model.mode == .expanded {
                DockView().transition(.dock)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .id(settings.language) // re-render strings when the language changes
    }

    private func shape(size: CGSize) -> some View {
        ZStack(alignment: .top) {
            NotchBackground(expanded: model.mode == .expanded)
                .clipShape(NotchShape(bottomRadius: model.cornerRadius))
                .overlay(
                    NotchShape(bottomRadius: model.cornerRadius)
                        .stroke(Color.white.opacity(model.mode == .expanded ? 0.07 : 0), lineWidth: 1)
                )
                .overlay(
                    NotchShape(bottomRadius: model.cornerRadius)
                        .stroke(model.dropTargeted ? Theme.accent : .clear, lineWidth: 2)
                )

            Group {
                switch model.mode {
                case .collapsed:
                    CollapsedView()
                        .contentShape(Rectangle())
                        .onTapGesture { NotchController.shared.expand() }
                        .transition(.notchSmall)
                case .toast:
                    ToastView()
                        .onTapGesture { NotchController.shared.expand(module: .rak) }
                        .transition(.notchSmall)
                case .expanded:
                    ExpandedView()
                        .transition(.notchExpanded)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(NotchShape(bottomRadius: model.cornerRadius))
        .opacity(model.mode == .collapsed && model.pillStyle == .hidden ? 0 : 1)
        .onDrop(of: [.fileURL], isTargeted: $model.dropTargeted) { providers in
            ClipboardStore.shared.addDropped(providers: providers)
            return true
        }
        .onChange(of: model.dropTargeted) { _, targeted in
            if targeted && model.mode != .expanded {
                NotchController.shared.expand(module: .rak)
            }
        }
    }
}

// MARK: - Transitions

extension AnyTransition {
    /// Expanded content: appears once the shape is about 70 % open, growing down from the
    /// top edge; leaves quickly so it never lingers while the shape shrinks.
    static var notchExpanded: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .top))
                .animation(.easeOut(duration: 0.2).delay(0.14).speed(NotchTiming.speed)),
            removal: .opacity.animation(.easeIn(duration: 0.1).speed(NotchTiming.speed)))
    }

    /// Pill / toast content: fades in after the shape has mostly shrunk back.
    static var notchSmall: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.15).delay(0.18).speed(NotchTiming.speed)),
            removal: .opacity.animation(.easeIn(duration: 0.08).speed(NotchTiming.speed)))
    }

    /// Module switch: old content is gone (0.1 s) before the new one starts (at 0.1 s),
    /// so the two are never visible together.
    static var moduleSwap: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(y: -6))
                .animation(.easeOut(duration: 0.18).delay(0.1).speed(NotchTiming.speed)),
            removal: .opacity.animation(.easeIn(duration: 0.1).speed(NotchTiming.speed)))
    }
}

// MARK: - Collapsed (live activity)

struct CollapsedView: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var player: NowPlayingService
    @ObservedObject var pomodoro = PomodoroTimer.shared

    private var musicPlaying: Bool { player.info.hasContent && player.info.isPlaying }

    var body: some View {
        HStack(spacing: 0) {
            if model.liveActivity {
                HStack(spacing: 6) {
                    if pomodoro.isActive {
                        PomodoroRing(progress: pomodoro.progress, color: pomodoro.phase.color)
                        Text(pomodoro.timeText)
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            .foregroundStyle(pomodoro.phase.color)
                    } else if let art = player.info.artwork {
                        Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                            .frame(width: 20, height: 20)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 14)
                .frame(width: NotchModel.wingWidth)

                Spacer(minLength: model.notchSize.width)

                HStack(spacing: 6) {
                    Spacer(minLength: 0)
                    if musicPlaying {
                        if pomodoro.isActive, let art = player.info.artwork {
                            Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                                .frame(width: 18, height: 18)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        EqualizerView(playing: true, color: player.info.source.color)
                    } else if pomodoro.isActive {
                        Image(systemName: pomodoro.isRunning ? "timer" : "pause.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(pomodoro.phase.color)
                    }
                }
                .padding(.trailing, 16)
                .frame(width: NotchModel.wingWidth)
            }
        }
        .frame(height: model.notchSize.height)
    }
}

/// Small orange ring used for the Pomodoro live activity (phase 2 placeholder).
struct PomodoroRing: View {
    var progress: Double
    var color: Color = Theme.orange
    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.3), lineWidth: 2.5)
            Circle().trim(from: 0, to: max(0.001, progress))
                .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 14, height: 14)
    }
}

/// Four-bar animated equalizer.
struct EqualizerView: View {
    var playing: Bool
    var color: Color = .white

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 12, paused: !playing)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2.5) {
                ForEach(0..<4, id: \.self) { i in
                    let phase = t * (5.5 + Double(i) * 1.7) + Double(i) * 1.3
                    let h = playing ? 4 + (sin(phase) * 0.5 + 0.5) * 10 : 3
                    Capsule().fill(color)
                        .frame(width: 3, height: h)
                        .animation(.easeInOut(duration: 0.12), value: h)
                }
            }
            .frame(height: 16)
        }
    }
}

// MARK: - Toast

struct ToastView: View {
    @EnvironmentObject var model: NotchModel

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: model.notchSize.height)
            HStack(spacing: 8) {
                Image(systemName: model.toastIcon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text(model.toastText)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
    }
}

// MARK: - Expanded

struct ExpandedView: View {
    @EnvironmentObject var model: NotchModel

    var body: some View {
        VStack(spacing: 0) {
            HeaderView()
                .padding(.horizontal, 28)
                .frame(height: NotchModel.headerHeight)
                .padding(.top, model.notchSize.height + 2)
            // Each module gets exactly its own height, pinned to the top, so switching
            // modules is a cross-fade inside a smoothly resizing notch; content that is
            // too tall is clipped at the bottom instead of pushing the header up.
            ZStack(alignment: .top) {
                let m = model.module
                ModuleContent(module: m)
                    .frame(width: NotchModel.expandedWidth, height: model.contentHeight(for: m), alignment: .top)
                    .id(m)
                    .transition(.moduleSwap)
            }
            .frame(width: NotchModel.expandedWidth, alignment: .top)
            .frame(maxHeight: .infinity, alignment: .top)
            .clipped()
        }
        .frame(width: NotchModel.expandedWidth)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

struct ModuleContent: View {
    let module: Module

    var body: some View {
        switch module {
        case .rak: RakView()
        case .media: MediaView()
        case .pomodoro: PomodoroView()
        case .calendar: CalendarModuleView()
        case .tasks: TasksModuleView()
        case .dayprogress: DayProgressView()
        case .weather: WeatherView()
        case .notes: NotesModuleView()
        case .screentime: ScreenTimeView()
        case .health: HealthView()
        case .dashboard: DashboardView()
        case .shortcuts: ShortcutsView()
        case .settings: SettingsModuleView()
        default: ComingSoonView(module: module)
        }
    }
}

struct HeaderView: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var store: ClipboardStore
    @EnvironmentObject var player: NowPlayingService

    var subtitle: String {
        switch model.module {
        case .rak: return L.f("rak.subtitle", store.items.count)
        case .media: return player.info.hasContent ? player.info.sourceName : L.t("media.subtitle.none")
        default: return model.module.subtitle
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                // The header stays put while switching modules; only its words change, at
                // once, so two titles are never drawn over each other.
                Text(model.module.title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .contentTransition(.identity)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .contentTransition(.identity)
            }
            .transaction { $0.animation = nil }
            Spacer(minLength: 20)

            HStack(spacing: 8) {
                HeaderIconButton(icon: "checklist.checked", help: tr("Pengingat baru", "New reminder")) {
                    NotchController.shared.setModule(.tasks)
                    var d = ReminderDraft(); d.hasDate = true
                    TasksUIState.shared.draft = d
                }
                HeaderIconButton(icon: "calendar.badge.plus", help: tr("Acara baru", "New event")) {
                    NotchController.shared.setModule(.calendar)
                    CalendarUIState.shared.draft = EventDraft(day: Date())
                }
                HeaderIconButton(icon: "gearshape.fill", help: L.t("module.settings")) {
                    NotchController.shared.setModule(.settings)
                }
            }
            HeaderWeather()
                .padding(.leading, 6)
            HeaderIconButton(icon: "chevron.up", help: tr("Tutup", "Close")) {
                NotchController.shared.collapse()
            }
            .padding(.leading, 4)
        }
        .frame(height: 44)
    }
}

struct ComingSoonView: View {
    let module: Module
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: module.icon)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Theme.secondary)
            Text(L.t("comingSoon"))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
            Text(L.t("comingSoon.sub"))
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
        }
        .padding(.bottom, 20)
    }
}

/// Header tab icon drawn from a pre-tinted NSImage, so its colour never depends on
/// SwiftUI's symbol rendering state.
struct TabIcon: View {
    let name: String
    let color: NSColor
    var size: CGFloat = 12.5

    var body: some View {
        Image(nsImage: Self.image(name, color, size))
    }

    private static var cache: [String: NSImage] = [:]

    static func image(_ name: String, _ color: NSColor, _ size: CGFloat = 12.5) -> NSImage {
        let key = "\(name)|\(color)|\(size)"
        if let img = cache[key] { return img }
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
            .applying(.init(paletteColors: [color]))
        let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) ?? NSImage()
        img.isTemplate = false
        cache[key] = img
        return img
    }
}
