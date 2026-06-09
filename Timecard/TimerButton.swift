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
    /// Replaces the default "Tap to start" subtitle when set (e.g. "Tap to
    /// assign" in the reassignment picker).
    var subtitleOverride: String? = nil
    /// Invoked on tap; the caller starts/restarts this timer.
    let action: () -> Void

    /// The timer's color as a SwiftUI color.
    private var color: Color { Color(timerColor) }

    /// Legible text color when the button is filled with `color`: dark text on
    /// light colors, light text on dark ones.
    private var activeForeground: Color { timerColor.isLight ? .black : .white }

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
                Text(subtitleOverride ?? (isActive ? "Running · tap to restart" : "Tap to start"))
                    .font(.caption2)
                    .opacity(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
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
/// tapped; the optional context menu lets the folder be renamed.
struct FolderCell: View {
    let name: String
    /// Count of immediate items (subfolders + timers) shown as a subtitle.
    let itemCount: Int
    let action: () -> Void
    var onRename: (() -> Void)?

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "folder.fill")
                    .font(.title3)
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.headline)
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    Text("^[\(itemCount) item](inflect: true)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .padding(.horizontal, 14)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color(.separator), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let onRename {
                Button { onRename() } label: { Label("Rename Folder", systemImage: "pencil") }
            }
        }
        .accessibilityLabel("\(name) folder, \(itemCount) items")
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
