import SwiftUI
import TimecardKit

/// The top-of-screen display of the currently running timer.
///
/// When a timer is running it shows the timer's name and a live `HH:MM:SS`
/// clock that ticks every second via `TimelineView` (which only updates while
/// on screen, so it's energy-friendly). When idle it shows a muted placeholder.
struct ActiveTimerHeader: View {
    @EnvironmentObject private var store: TimecardStore

    var body: some View {
        VStack(spacing: 8) {
            if let run = store.activeRun {
                Text(run.timerName)
                    .font(.title2.weight(.semibold))
                    .lineLimit(1)

                // Re-render once per second to advance the elapsed clock.
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(DurationFormatter.hms(run.elapsed(asOf: context.date)))
                        .font(.system(size: 56, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .contentTransition(.numericText())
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
        .animation(.default, value: store.activeRun?.timerID)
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
