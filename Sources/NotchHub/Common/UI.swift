import SwiftUI

/// Inline two-language string: `tr("Hari ini", "Today")`.
func tr(_ id: String, _ en: String) -> String {
    AppSettings.shared.language == .id ? id : en
}

var appLocale: Locale { Locale(identifier: AppSettings.shared.language == .id ? "id_ID" : "en_US") }

extension Date {
    func formatted(_ format: String) -> String {
        let f = DateFormatter()
        f.locale = appLocale
        f.setLocalizedDateFormatFromTemplate(format)
        return f.string(from: self)
    }
}

/// Dark rounded card used by every module.
struct Card<Content: View>: View {
    var padding: CGFloat = 12
    var fill: Color = Theme.card
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 18).fill(fill))
    }
}

struct SectionLabel: View {
    let text: String
    var color: Color = Theme.tertiary
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10.5, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(color)
    }
}

/// Generic ring (Pomodoro, Fitness, progress).
struct RingView: View {
    var progress: Double
    var color: Color
    var lineWidth: CGFloat = 10
    var trackOpacity: Double = 0.18

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(trackOpacity), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.0001, min(1, progress)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(progress > 0.001 ? 1 : 0)
                .animation(.easeInOut(duration: 0.4), value: progress)
        }
    }
}

struct BarProgress: View {
    var progress: Double
    var color: Color
    var height: CGFloat = 8
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.1))
                Capsule().fill(color).frame(width: max(height, g.size.width * min(1, max(0, progress))))
            }
        }
        .frame(height: height)
    }
}

/// Card shown when a module needs a permission or setup.
struct PermissionCard: View {
    let icon: String
    let title: String
    let message: String
    let button: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 18) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Theme.orange)
                .frame(width: 60)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                Text(message).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(button, action: action)
                .buttonStyle(PillButtonStyle(fill: Theme.accent, foreground: .white, bold: true))
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
    }
}

func minutesToClock(_ m: Int) -> String { String(format: "%02d.%02d", (m / 60) % 24, m % 60) }

func openSystemSettings(_ anchor: String) {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
        NSWorkspace.shared.open(url)
    }
}
