import SwiftUI
import UniformTypeIdentifiers

struct NotchRootView: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let size = model.currentSize
        ZStack(alignment: .top) {
            NotchShape(bottomRadius: model.cornerRadius)
                .fill(Theme.background)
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
                case .toast:
                    ToastView()
                        .onTapGesture { NotchController.shared.expand(module: .rak) }
                case .expanded:
                    ExpandedView()
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
        }
        .frame(width: size.width, height: size.height)
        .clipShape(NotchShape(bottomRadius: model.cornerRadius))
        .onDrop(of: [.fileURL], isTargeted: $model.dropTargeted) { providers in
            ClipboardStore.shared.addDropped(providers: providers)
            return true
        }
        .onChange(of: model.dropTargeted) { _, targeted in
            if targeted && model.mode != .expanded {
                NotchController.shared.expand(module: .rak)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .id(settings.language) // re-render strings when the language changes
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
                .padding(.top, model.notchSize.height + 2)
            Group {
                switch model.module {
                case .rak: RakView()
                case .media: MediaView()
                case .pomodoro: PomodoroView()
                case .calendar: CalendarModuleView()
                case .tasks: TasksModuleView()
                case .dayprogress: DayProgressView()
                case .weather: WeatherView()
                case .settings: SettingsModuleView()
                default: ComingSoonView(module: model.module)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                Text(model.module.title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 20)

            HStack(spacing: 2) {
                ForEach(AppSettings.shared.visibleModules) { m in
                    let selected = model.module == m
                    ZStack {
                        Capsule().fill(selected ? Color.white : Color.clear)
                        TabIcon(name: m.icon, color: selected ? .black : NSColor(white: 0.62, alpha: 1))
                    }
                    .frame(width: 30, height: 26)
                    .contentShape(Capsule())
                    .onTapGesture { NotchController.shared.setModule(m) }
                    .id("\(m.rawValue)-\(selected)")
                    .help(m.title)
                }
            }
            .padding(3)
            .background(Capsule().fill(Theme.card))

            Button { NotchController.shared.collapse() } label: {
                Image(systemName: "chevron.up")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Theme.card))
            }
            .buttonStyle(.plain)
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

struct SettingsModuleView: View {
    @EnvironmentObject var settings: AppSettings
    @Local private var axTrusted = Accessibility.isTrusted

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            row(L.t("settings.language")) {
                Picker("", selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 300)
            }
            row(L.t("settings.hover")) {
                Toggle("", isOn: $settings.openOnHover).toggleStyle(.switch).labelsHidden()
            }
            row(L.t("settings.ax")) {
                HStack(spacing: 10) {
                    Text(axTrusted ? L.t("settings.ax.ok") : L.t("settings.ax.missing"))
                        .foregroundStyle(axTrusted ? Theme.spotify : Theme.orange)
                    if !axTrusted {
                        Button(L.t("ax.button")) { Accessibility.requestAndOpenSettings() }
                    }
                }
                .font(.system(size: 13, weight: .medium))
            }
            Text(L.t("settings.shortcuts"))
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onReceive(Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()) { _ in
            axTrusted = Accessibility.isTrusted
        }
    }

    private func row<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        HStack {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 220, alignment: .leading)
            content()
            Spacer()
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
    }
}


/// Header tab icon drawn from a pre-tinted NSImage, so its colour never depends on
/// SwiftUI's symbol rendering state.
struct TabIcon: View {
    let name: String
    let color: NSColor

    var body: some View {
        Image(nsImage: Self.image(name, color))
    }

    private static var cache: [String: NSImage] = [:]

    static func image(_ name: String, _ color: NSColor) -> NSImage {
        let key = "\(name)|\(color)"
        if let img = cache[key] { return img }
        let config = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .semibold)
            .applying(.init(paletteColors: [color]))
        let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) ?? NSImage()
        img.isTemplate = false
        cache[key] = img
        return img
    }
}
