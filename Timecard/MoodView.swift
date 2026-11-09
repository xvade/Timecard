import SwiftUI
import TimecardKit

extension MoodLog {
    /// The app's mood log. UI tests get a throwaway file so they never touch
    /// real data.
    static let shared: MoodLog = UITestSupport.isRunning
        ? MoodLog(url: FileManager.default.temporaryDirectory
            .appendingPathComponent("UITest-Moods-\(UUID().uuidString).csv"))
        : .documentsLog()
}

/// The mood page (left of Home): one button per rating, 5 at the top down to
/// -5, each tap appended to `Timecard-Moods.csv` with the time it was pressed.
/// Deliberately shows nothing about earlier ratings: a haptic and a brief
/// (2-second) highlight of the pressed button confirm the tap.
struct MoodView: View {
    private let log = MoodLog.shared
    /// Bumped on every successful record, to fire the haptic.
    @State private var recordedCount = 0
    /// The button just pressed, highlighted until ``highlightDuration`` passes.
    @State private var highlighted: Int?
    static let highlightDuration: Duration = .seconds(2)

    var body: some View {
        VStack(spacing: 8) {
            Text("Mood")
                .font(.title2.weight(.semibold))

            ForEach(MoodLog.values.reversed(), id: \.self) { value in
                Button {
                    record(value)
                } label: {
                    Text("\(value)")
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Self.color(for: value).opacity(highlighted == value ? 0.55 : 0.2))
                        .foregroundStyle(Color.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("mood-\(value)")
                .accessibilityAddTraits(highlighted == value ? .isSelected : [])
            }
        }
        .padding()
        .sensoryFeedback(.success, trigger: recordedCount)
        .task(id: recordedCount) {
            // Restarts on every press, so only the latest press clears it.
            guard highlighted != nil else { return }
            try? await Task.sleep(for: Self.highlightDuration)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) { highlighted = nil }
        }
    }

    private func record(_ value: Int) {
        let entry = MoodEntry(time: Date(), value: value)
        do {
            try log.append(entry)
            highlighted = value
            recordedCount += 1
            MoodActivityController.moodRecorded(at: entry.time)
        } catch {
            // Best-effort, like the other logs; the button just doesn't confirm.
        }
    }

    /// Red for low, gray at 0, green for high.
    private static func color(for value: Int) -> Color {
        switch value {
        case ..<0: return .red
        case 0: return .gray
        default: return .green
        }
    }
}

#Preview {
    MoodView()
}
