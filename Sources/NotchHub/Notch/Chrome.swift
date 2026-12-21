import AppKit
import SwiftUI

// MARK: - Glass

/// Blurs whatever is behind the panel (the wallpaper, other windows).
struct VisualEffectBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active          // the panel is rarely key; keep the blur on anyway
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

/// Fill of the notch shape. Closed it is solid black, so it melts into the camera
/// housing; open, the top stays black and the lower part turns into smoky glass.
struct NotchBackground: View {
    var expanded: Bool

    var body: some View {
        ZStack {
            VisualEffectBlur(material: .hudWindow)
                .opacity(expanded ? 1 : 0)
            LinearGradient(stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: expanded ? 0.16 : 1),
                .init(color: .black.opacity(expanded ? 0.74 : 1), location: 1),
            ], startPoint: .top, endPoint: .bottom)
        }
    }
}

// MARK: - Dock

/// Floating row of module icons under the open notch.
struct DockView: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let modules = settings.visibleModules
        HStack(spacing: NotchModel.dockSpacing) {
            ForEach(modules) { m in
                DockIcon(module: m, selected: model.module == m)
            }
        }
        .padding(.horizontal, NotchModel.dockPadding)
        .frame(width: NotchModel.dockWidth(count: modules.count), height: NotchModel.dockHeight)
        .background(
            ZStack {
                VisualEffectBlur(material: .hudWindow)
                Color.black.opacity(0.55)
            }
            .clipShape(Capsule())
        )
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
    }
}

private struct DockIcon: View {
    let module: Module
    let selected: Bool
    @Local private var hover = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.white.opacity(selected ? 0.18 : (hover ? 0.08 : 0)))
            TabIcon(name: module.icon, color: selected || hover ? .white : NSColor(white: 0.72, alpha: 1), size: 15)
        }
        .frame(width: NotchModel.dockIconWidth, height: NotchModel.dockHeight - 10)
        .scaleEffect(hover && !selected ? 1.1 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hover)
        .animation(.easeOut(duration: 0.15), value: selected)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { NotchController.shared.setModule(module) }
        .help(module.title)
    }
}

extension AnyTransition {
    /// The dock drops in just after the notch has opened and leaves first when it closes.
    static var dock: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(y: -14)).combined(with: .scale(scale: 0.94, anchor: .top))
                .animation(.spring(response: 0.34, dampingFraction: 0.78).delay(0.12).speed(NotchTiming.speed)),
            removal: .opacity.animation(.easeIn(duration: 0.08).speed(NotchTiming.speed)))
    }
}

// MARK: - Header bits

/// Round icon button used in the header's right-hand cluster.
struct HeaderIconButton: View {
    let icon: String
    let help: String
    let action: () -> Void
    @Local private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(hover ? .white : Theme.secondary)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.white.opacity(hover ? 0.12 : 0.06)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
        .help(help)
    }
}

/// "29°C ☀️" in the header; opens the Weather module.
struct HeaderWeather: View {
    @ObservedObject var weather = WeatherService.shared

    var body: some View {
        if let w = weather.now {
            HStack(spacing: 6) {
                Text("\(Int(w.temp.rounded()))°C")
                    .font(.system(size: 17, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
                Image(systemName: WeatherService.symbol(w.code, day: w.isDay))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 17))
            }
            .contentShape(Rectangle())
            .onTapGesture { NotchController.shared.setModule(.weather) }
            .help(w.place)
        }
    }
}
