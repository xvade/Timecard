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
    /// The timer's display color — its top-level group's color, resolved by the
    /// caller (all timers in a folder share one color).
    let timerColor: TimerColor
    /// When `true`, show the timer's folder path above its name. Used in search
    /// results (where timers from different folders are mixed) to disambiguate.
    var showsFolderPath: Bool = false
    /// A subtitle shown under the name (e.g. "Tap to assign" in the
    /// reassignment picker). Idle timers otherwise show none.
    var subtitleOverride: String? = nil
    /// Invoked on tap; the caller starts/restarts this timer.
    let action: () -> Void

    /// The timer's color as a SwiftUI color.
    private var color: Color { Color(timerColor) }

    /// Legible text color when the button is filled with `color`: dark text on
    /// light colors, light text on dark ones.
    private var activeForeground: Color { timerColor.isLight ? .black : .white }

    /// The line under the name: the override, else a restart hint while
    /// running, else nothing.
    private var subtitle: String? {
        subtitleOverride ?? (isActive ? "Running · tap to restart" : nil)
    }

    /// Folder path rendered as a breadcrumb, e.g. "Work › Meetings".
    private var folderBreadcrumb: String {
        timer.folderComponents.joined(separator: " › ")
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                if showsFolderPath && !timer.folderComponents.isEmpty {
                    Text(folderBreadcrumb)
                        .font(.caption2)
                        .opacity(0.7)
                        .lineLimit(1)
                }
                // Show only the leaf name; folders live in the breadcrumb above
                // (or in the surrounding navigation when browsing).
                Text(timer.displayName)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption2)
                        .opacity(0.8)
                }
            }
            // Padding sits inside the 72pt minimum so a one-line timer is
            // exactly as tall as a FolderCell; longer content still grows.
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 72)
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
        .accessibilityIdentifier("timer-\(timer.displayName)")
        .accessibilityHint(isActive ? "Running. Double tap to restart." : "Double tap to start.")
    }
}

/// A tappable folder cell in the drill-down browser. Opens the folder when
/// tapped; the optional context menu lets the folder be renamed. Tinted with the
/// color its timers share (their top-level group's), like an idle timer button.
struct FolderCell: View {
    let name: String
    /// The color of the timers inside, resolved by the caller.
    let folderColor: TimerColor
    let action: () -> Void
    var onRename: (() -> Void)?

    private var color: Color { Color(folderColor) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(name)
                    .font(.headline)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .padding(.horizontal, 14)
            .background(color.opacity(0.18))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(color.opacity(0.5), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let onRename {
                Button { onRename() } label: { Label("Rename Folder", systemImage: "pencil") }
            }
        }
        .accessibilityLabel("\(name) folder")
        .accessibilityIdentifier("folder-\(name)")
        .accessibilityHint("Double tap to open.")
    }
}

#Preview {
    VStack {
        TimerButton(timer: TimerDefinition(name: "Work"), isActive: true, timerColor: .presets[0]) {}
        TimerButton(timer: TimerDefinition(name: "Email"), isActive: false, timerColor: .presets[6]) {}
    }
    .padding()
}
