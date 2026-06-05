import SwiftUI
import TimecardKit

/// The fixed "Stop current timer" control.
///
/// Unlike the timer buttons above it, this is a permanent part of the UI and is
/// never user-editable. It ends the current run (recording it) and leaves the
/// app idle. It's disabled when nothing is running.
struct StopButton: View {
    @EnvironmentObject private var store: TimecardStore

    var body: some View {
        Button(role: .destructive) {
            store.stopTimer()
        } label: {
            Label("Stop Current Timer", systemImage: "stop.fill")
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(.red)
        .controlSize(.large)
        .disabled(!store.isRunning)
        .accessibilityHint("Stops the running timer and records the run.")
    }
}

#Preview("Running") {
    StopButton()
        .environmentObject(TimecardStore.previewStore(running: true))
        .padding()
}

#Preview("Idle") {
    StopButton()
        .environmentObject(TimecardStore.previewStore(running: false))
        .padding()
}
