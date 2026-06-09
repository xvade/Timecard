import SwiftUI
import TimecardKit

/// The top-of-screen display of the currently running timer.
///
/// When a timer is running it shows the timer's name and a live `HH:MM:SS`
/// clock that ticks every second via `TimelineView` (which only updates while
/// on screen, so it's energy-friendly). When idle it shows a muted placeholder.
struct ActiveTimerHeader: View {
    @EnvironmentObject private var store: TimecardStore

    /// The definition for the running timer, if any — used to read its color.
    /// (A running timer always still exists in the list, since deleting one
    /// stops it.)
    private var runningTimer: TimerDefinition? {
        guard let run = store.activeRun else { return nil }
        return store.timers.first { $0.id == run.timerID }
    }

    /// The running timer's color (its top-level group's color), if running.
    private var runningColor: TimerColor? {
        runningTimer.map { store.color(for: $0) }
    }

    /// Color to fill the header band with while a timer runs; `nil` when idle.
    private var bandColor: Color? {
        guard store.activeRun != nil else { return nil }
        return runningColor.map { Color($0) } ?? .accentColor
    }

    /// Legible text/icon color on top of `bandColor`.
    private var bandForeground: Color {
        (runningColor?.isLight ?? false) ? .black : .white
    }

    /// The running timer's path, parsed from the active run's stored name.
    private var runningPath: TimerPath? {
        store.activeRun.map { TimerPath($0.timerName) }
    }

    var body: some View {
        VStack(spacing: 8) {
            if let run = store.activeRun {
                // Folder breadcrumb above the leaf name, when the timer is nested.
                if let folders = runningPath?.folderComponents, !folders.isEmpty {
                    Text(folders.joined(separator: " › "))
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                        .foregroundStyle(bandForeground.opacity(0.85))
                }
                Text(runningPath?.displayName ?? run.timerName)
                    .font(.title2.weight(.semibold))
                    .lineLimit(1)
                    .foregroundStyle(bandForeground)

                // Re-render once per second to advance the elapsed clock.
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(DurationFormatter.hms(run.elapsed(asOf: context.date)))
                        .font(.system(size: 56, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(bandForeground)
                }
            } else {
                Text("No timer running")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Text(DurationFormatter.hms(0))
                    .font(.system(size: 56, weight: .bold, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .padding(.horizontal, 16)
        // The band takes on the running timer's color, matching its button.
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(bandColor ?? .clear)
        )
        .padding(.horizontal)
        .animation(.default, value: store.activeRun?.timerID)
        .animation(.default, value: bandColor)
    }
}

#Preview("Running") {
    ActiveTimerHeader()
        .environmentObject(TimecardStore.previewStore(running: true))
}

#Preview("Idle") {
    ActiveTimerHeader()
        .environmentObject(TimecardStore.previewStore(running: false))
}
