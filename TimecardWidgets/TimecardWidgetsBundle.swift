import ActivityKit
import SwiftUI
import WidgetKit

@main
struct TimecardWidgetsBundle: WidgetBundle {
    var body: some Widget {
        MoodLiveActivity()
    }
}

/// Lock Screen banner (and Dynamic Island) showing how long it has been since
/// the last mood rating. Shows only the elapsed time, never the rating itself.
struct MoodLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MoodActivityAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "face.smiling")
                    .font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Since last mood")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(context.state.lastMoodAt, style: .relative)
                        .font(.title3.weight(.semibold).monospacedDigit())
                }
                Spacer(minLength: 0)
            }
            .padding()
            .activityBackgroundTint(nil)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "face.smiling")
                        .font(.title2)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text("Since last mood")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(context.state.lastMoodAt, style: .relative)
                            .font(.headline.monospacedDigit())
                    }
                }
            } compactLeading: {
                Image(systemName: "face.smiling")
            } compactTrailing: {
                elapsedTimer(since: context.state.lastMoodAt)
                    .frame(maxWidth: 56)
            } minimal: {
                Image(systemName: "face.smiling")
            }
        }
    }

    /// A count-up clock (`1:23:45`), compact enough for the Dynamic Island.
    private func elapsedTimer(since start: Date) -> some View {
        Text(timerInterval: start...Date.distantFuture, countsDown: false)
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
    }
}
