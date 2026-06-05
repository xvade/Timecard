import Foundation

/// An RGB color attached to a timer, stored in a platform-neutral form (plain
/// numbers) so the kit stays free of any UI framework. The app maps this to and
/// from a SwiftUI `Color`.
///
/// Components are clamped to the `0...1` range. A small curated ``presets``
/// palette is provided for quick selection and for auto-assigning distinct
/// colors to new timers; the UI also allows picking any custom color.
public struct TimerColor: Codable, Equatable, Hashable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = TimerColor.clamp(red)
        self.green = TimerColor.clamp(green)
        self.blue = TimerColor.clamp(blue)
    }

    private static func clamp(_ value: Double) -> Double { min(1, max(0, value)) }

    /// WCAG relative luminance (0 = black, 1 = white). Used to choose a legible
    /// foreground: dark text on light colors, light text on dark colors.
    public var luminance: Double {
        func linearize(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(red) + 0.7152 * linearize(green) + 0.0722 * linearize(blue)
    }

    /// Whether this is a "light" color, i.e. dark text reads better on top of it.
    public var isLight: Bool { luminance > 0.6 }

    /// A curated palette (approximate Apple system colors) for quick selection.
    public static let presets: [TimerColor] = [
        TimerColor(red: 0.00, green: 0.48, blue: 1.00), // blue
        TimerColor(red: 0.35, green: 0.34, blue: 0.84), // indigo
        TimerColor(red: 0.69, green: 0.32, blue: 0.87), // purple
        TimerColor(red: 1.00, green: 0.18, blue: 0.33), // red
        TimerColor(red: 1.00, green: 0.58, blue: 0.00), // orange
        TimerColor(red: 1.00, green: 0.80, blue: 0.00), // yellow
        TimerColor(red: 0.20, green: 0.78, blue: 0.35), // green
        TimerColor(red: 0.19, green: 0.69, blue: 0.78), // teal
        TimerColor(red: 0.64, green: 0.52, blue: 0.37), // brown
        TimerColor(red: 0.56, green: 0.56, blue: 0.58), // gray
    ]

    /// Fallback color for timers saved before colors existed, or when none is
    /// chosen.
    public static let `default` = presets[0]

    /// A preset chosen by index so auto-created timers get varied, distinct
    /// colors. Wraps around (and tolerates negative indices).
    public static func preset(forIndex index: Int) -> TimerColor {
        presets[((index % presets.count) + presets.count) % presets.count]
    }
}
