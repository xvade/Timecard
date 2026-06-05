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
            .background(isActive ? Color.accentColor : Color(.secondarySystemBackground))
            .foregroundStyle(isActive ? Color.white : Color.primary)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isActive ? Color.accentColor : Color(.separator), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(timer.name)
        .accessibilityHint(isActive ? "Running. Double tap to restart." : "Double tap to start.")
    }
}

#Preview {
    VStack {
        TimerButton(timer: TimerDefinition(name: "Work"), isActive: true) {}
        TimerButton(timer: TimerDefinition(name: "Email"), isActive: false) {}
    }
    .padding()
}
