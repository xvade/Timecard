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
    /// The small form used in the Home grid (three to a row): smaller type, no
    /// "running" subtitle, and it fills whatever cell it is given.
    var isCompact: Bool = false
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
        subtitleOverride ?? (isActive && !isCompact ? "Running · tap to restart" : nil)
    }

    private var cornerRadius: CGFloat { isCompact ? 12 : 14 }

    /// Folder path rendered as a breadcrumb, e.g. "Work › Meetings".
    private var folderBreadcrumb: String {
        timer.folderComponents.joined(separator: " › ")
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: isCompact ? 1 : 4) {
                if showsFolderPath && !timer.folderComponents.isEmpty {
                    Text(folderBreadcrumb)
                        .font(.caption2)
                        .opacity(0.7)
                        .lineLimit(1)
                }
                // Show only the leaf name; folders live in the breadcrumb above
                // (or in the surrounding navigation when browsing).
                Text(timer.displayName)
                    .font(isCompact ? .subheadline.weight(.semibold) : .headline)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(isCompact ? 0.75 : 1)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption2)
                        .opacity(0.8)
                }
            }
            // Padding sits inside the 72pt minimum so a one-line timer is
            // exactly as tall as a FolderCell; longer content still grows.
            .padding(.vertical, isCompact ? 2 : 8)
            .padding(.horizontal, isCompact ? 4 : 6)
            .frame(maxWidth: .infinity, minHeight: isCompact ? nil : 72, maxHeight: isCompact ? .infinity : nil)
            // Running timer: solid color. Idle: a light tint of the same color
            // so each timer's color is visible in both states.
            .background(isActive ? color : color.opacity(0.18))
            .foregroundStyle(isActive ? activeForeground : Color.primary)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(color.opacity(isActive ? 1 : 0.5), lineWidth: isActive ? 2 : 1)
            )
            .contentShape(Rectangle())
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
    /// The small form used in the Home grid; see ``TimerButton/isCompact``.
    var isCompact: Bool = false
    let action: () -> Void
    var onRename: (() -> Void)?

    private var color: Color { Color(folderColor) }
    private var cornerRadius: CGFloat { isCompact ? 12 : 14 }

    var body: some View {
        Button(action: action) {
            HStack(spacing: isCompact ? 2 : 12) {
                Text(name)
                    .font(isCompact ? .subheadline.weight(.semibold) : .headline)
                    .foregroundStyle(Color.primary)
                    .lineLimit(isCompact ? 2 : 1)
                    .minimumScaleFactor(isCompact ? 0.75 : 1)
                Spacer(minLength: isCompact ? 0 : 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, isCompact ? 8 : 14)
            .frame(maxWidth: .infinity, minHeight: isCompact ? nil : 72, maxHeight: isCompact ? .infinity : nil)
            .background(color.opacity(0.18))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(color.opacity(0.5), lineWidth: 1)
            )
            .contentShape(Rectangle())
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

/// One option of an "and" node's choice in the Home grid (a class, an
/// activity). It looks like an idle timer button, because picking the last one
/// starts a timer, but by itself it is only part of one. `isPartOfRunningTimer`
/// marks the options the running timer was made of.
struct ChoiceCell: View {
    let label: String
    let groupColor: TimerColor
    var isPartOfRunningTimer = false
    let action: () -> Void

    private var color: Color { Color(groupColor) }

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.primary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(color.opacity(isPartOfRunningTimer ? 0.4 : 0.18))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(color.opacity(isPartOfRunningTimer ? 1 : 0.5),
                                      lineWidth: isPartOfRunningTimer ? 2 : 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier("choice-\(label)")
        .accessibilityHint("Double tap to choose.")
    }
}

#Preview {
    VStack {
        TimerButton(timer: TimerDefinition(name: "Work"), isActive: true, timerColor: .presets[0]) {}
        TimerButton(timer: TimerDefinition(name: "Email"), isActive: false, timerColor: .presets[6]) {}
    }
    .padding()
}
