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
/// (2-second) highlight of the pressed button confirm the tap. The highlight
/// is also dropped the moment the page is swiped away or the app leaves the
/// foreground, so a returning visit never shows the last rating.
struct MoodView: View {
    /// Whether this is the page currently shown in the pager. The pager keeps
    /// the view alive off-screen, so this (not appear/disappear) tracks leaving.
    var isCurrentPage = true
    private let log = MoodLog.shared
    @Environment(\.scenePhase) private var scenePhase
    /// Bumped on every successful record, to fire the haptic.
    @State private var recordedCount = 0
    /// The button just pressed, highlighted until ``highlightDuration`` passes.
    @State private var highlighted: Int?
    static var highlightDuration: Duration {
        // UI tests can stretch it, to check that leaving clears it early.
        if UITestSupport.isRunning,
           let seconds = ProcessInfo.processInfo.environment["UITEST_MOOD_HIGHLIGHT_SECONDS"]
            .flatMap(Double.init) {
            return .seconds(seconds)
        }
        return .seconds(2)
    }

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
        .onChange(of: isCurrentPage) { _, isCurrent in
            if !isCurrent { clearHighlight() }
        }
        .onChange(of: scenePhase) { _, phase in
            // `.inactive` comes before the app-switcher snapshot is taken.
            if phase != .active { clearHighlight() }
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

    /// Drops the highlight immediately, with no fade.
    private func clearHighlight() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { highlighted = nil }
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
