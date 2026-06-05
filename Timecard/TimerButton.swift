import SwiftUI
import TimecardKit

/// A single tappable timer in the home-screen grid.
///
/// Tapping starts the timer (which stops whatever was running). The currently
/// running timer is highlighted and labeled so it's clear that tapping it again
/// restarts it.
struct TimerButton: View {
    let timer: TimerDefinition
    /// Whether this timer is the one currently running.
    let isActive: Bool
    /// Invoked on tap; the caller starts/restarts this timer.
    let action: () -> Void

    /// The timer's color as a SwiftUI color.
    private var color: Color { Color(timer.color) }

    /// Legible text color when the button is filled with `color`: dark text on
    /// light colors, light text on dark ones.
    private var activeForeground: Color { timer.color.isLight ? .black : .white }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Text(timer.name)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                Text(isActive ? "Running · tap to restart" : "Tap to start")
                    .font(.caption2)
                    .opacity(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .padding(.vertical, 8)
            // Running timer: solid color. Idle: a light tint of the same color
            // so each timer's color is visible in both states.
            .background(isActive ? color : color.opacity(0.18))
            .foregroundStyle(isActive ? activeForeground : Color.primary)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(color.opacity(isActive ? 1 : 0.5), lineWidth: isActive ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(timer.name)
        .accessibilityHint(isActive ? "Running. Double tap to restart." : "Double tap to start.")
    }
}

#Preview {
    VStack {
        TimerButton(timer: TimerDefinition(name: "Work", color: .presets[0]), isActive: true) {}
        TimerButton(timer: TimerDefinition(name: "Email", color: .presets[6]), isActive: false) {}
    }
    .padding()
}
