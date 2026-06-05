import SwiftUI
import TimecardKit

// Bridges the kit's UI-agnostic `TimerColor` to and from SwiftUI's `Color`.
// Kept in the app layer because `TimerColor` itself must not depend on any UI
// framework (so it stays testable on its own).

extension Color {
    /// Builds a SwiftUI color from a stored ``TimerColor``.
    init(_ timerColor: TimerColor) {
        self.init(
            red: timerColor.red,
            green: timerColor.green,
            blue: timerColor.blue
        )
    }
}

extension TimerColor {
    /// Extracts a stored color from a SwiftUI `Color` (e.g. one produced by the
    /// system color picker). Falls back to ``TimerColor/default`` if the
    /// components can't be resolved.
    init(_ color: Color) {
        let platformColor = UIColor(color)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        if platformColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
            self.init(red: Double(red), green: Double(green), blue: Double(blue))
        } else {
            self = .default
        }
    }
}
