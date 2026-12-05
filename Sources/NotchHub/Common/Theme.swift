import SwiftUI

/// Apple-like dark palette used across the notch.
enum Theme {
    static let background = Color.black
    static let card = Color(red: 0x11 / 255, green: 0x11 / 255, blue: 0x14 / 255)
    static let cardRaised = Color(red: 0x14 / 255, green: 0x14 / 255, blue: 0x17 / 255)
    static let field = Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x20 / 255)
    static let stroke = Color.white.opacity(0.08)
    static let text = Color.white
    static let secondary = Color(red: 235 / 255, green: 235 / 255, blue: 245 / 255).opacity(0.55)
    static let tertiary = Color(red: 235 / 255, green: 235 / 255, blue: 245 / 255).opacity(0.3)
    static let accent = Color(red: 0x0A / 255, green: 0x84 / 255, blue: 0xFF / 255)
    static let red = Color(red: 1, green: 0x45 / 255, blue: 0x3A / 255)
    static let orange = Color(red: 1, green: 0x9F / 255, blue: 0x0A / 255)
    static let appleMusic = Color(red: 0xFA / 255, green: 0x2D / 255, blue: 0x48 / 255)
    static let spotify = Color(red: 0x1D / 255, green: 0xB9 / 255, blue: 0x54 / 255)
    static let youtube = Color(red: 1, green: 0, blue: 0)
}

extension Animation {
    /// Critically damped (no overshoot): the notch grows and shrinks smoothly from the
    /// top edge instead of bouncing past its target size.
    static var notch: Animation { Animation.spring(response: 0.36, dampingFraction: 1.0).speed(NotchTiming.speed) }
}

/// Global speed of the notch's animations: 1 in the app; the --animtest harness slows
/// everything down so it can sample each transition densely.
enum NotchTiming {
    static var speed: Double = 1
}
