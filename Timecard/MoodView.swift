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
struct MoodView: View {
    private let log = MoodLog.shared
    /// The latest rating, shown as confirmation; loaded from the log on appear.
    @State private var lastEntry: MoodEntry?

    var body: some View {
        VStack(spacing: 8) {
            Text("Mood")
                .font(.title2.weight(.semibold))
            Text(lastEntryText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("mood-last")

            ForEach(MoodLog.values.reversed(), id: \.self) { value in
                Button {
                    record(value)
                } label: {
                    Text("\(value)")
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Self.color(for: value).opacity(lastEntry?.value == value ? 0.45 : 0.2))
                        .foregroundStyle(Color.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("mood-\(value)")
            }
        }
        .padding()
        .sensoryFeedback(.success, trigger: lastEntry)
        .onAppear { lastEntry = log.lastEntry() }
    }

    private var lastEntryText: String {
        guard let lastEntry else { return "Tap how you feel right now." }
        let time = lastEntry.time.formatted(date: .abbreviated, time: .shortened)
        return "Last: \(lastEntry.value) · \(time)"
    }

    private func record(_ value: Int) {
        let entry = MoodEntry(time: Date(), value: value)
        do {
            try log.append(entry)
            lastEntry = entry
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
