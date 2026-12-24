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

extension FocusLog {
    /// The app's focus log; a throwaway file under UI test, like the mood log.
    static let shared: FocusLog = UITestSupport.isRunning
        ? FocusLog(url: FileManager.default.temporaryDirectory
            .appendingPathComponent("UITest-Focus-\(UUID().uuidString).csv"))
        : .documentsLog()
}

/// The mood page (left of Home), in two halves: **focus** on the left and
/// **mood** on the right. Each half has one button per rating, 5 at the top
/// down to -5; a tap is appended with the time it was pressed to
/// `Timecard-Focus.csv` or `Timecard-Moods.csv`.
/// Deliberately shows nothing about earlier ratings: a haptic and a brief
/// (2-second) highlight of the pressed button confirm the tap. The highlight
/// is also dropped the moment the page is swiped away or the app leaves the
/// foreground, so a returning visit never shows the last rating.
struct MoodView: View {
    /// Whether this is the page currently shown in the pager. The pager keeps
    /// the view alive off-screen, so this (not appear/disappear) tracks leaving.
    var isCurrentPage = true
    private let log = MoodLog.shared
    private let focusLog = FocusLog.shared
    @Environment(\.scenePhase) private var scenePhase
    /// Bumped on every successful record, to fire the haptic.
    @State private var recordedCount = 0
    /// The mood button just pressed, highlighted until ``highlightDuration`` passes.
    @State private var highlighted: Int?
    /// The focus button just pressed, likewise.
    @State private var highlightedFocus: Int?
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
        HStack(alignment: .top, spacing: 12) {
            ratingColumn(
                title: "Focus", identifierPrefix: "focus", values: FocusLog.values,
                highlighted: highlightedFocus, color: Self.focusColor, onPress: recordFocus
            )
            ratingColumn(
                title: "Mood", identifierPrefix: "mood", values: MoodLog.values,
                highlighted: highlighted, color: Self.color, onPress: record
            )
        }
        .padding()
        .sensoryFeedback(.success, trigger: recordedCount)
        .task(id: recordedCount) {
            // Restarts on every press, so only the latest press clears it.
            guard highlighted != nil || highlightedFocus != nil else { return }
            try? await Task.sleep(for: Self.highlightDuration)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) {
                highlighted = nil
                highlightedFocus = nil
            }
        }
        .onChange(of: isCurrentPage) { _, isCurrent in
            if !isCurrent { clearHighlight() }
        }
        .onChange(of: scenePhase) { _, phase in
            // `.inactive` comes before the app-switcher snapshot is taken.
            if phase != .active { clearHighlight() }
        }
    }

    /// One half of the page: a title over a button per rating, highest first.
    private func ratingColumn(
        title: String,
        identifierPrefix: String,
        values: [Int],
        highlighted: Int?,
        color: @escaping (Int) -> Color,
        onPress: @escaping (Int) -> Void
    ) -> some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.title2.weight(.semibold))

            ForEach(values.reversed(), id: \.self) { value in
                Button {
                    onPress(value)
                } label: {
                    Text("\(value)")
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(color(value).opacity(highlighted == value ? 0.55 : 0.2))
                        .foregroundStyle(Color.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title) \(value)")
                .accessibilityIdentifier("\(identifierPrefix)-\(value)")
                .accessibilityAddTraits(highlighted == value ? .isSelected : [])
            }
        }
    }

    private func recordFocus(_ value: Int) {
        do {
            try focusLog.append(FocusEntry(time: Date(), value: value))
            highlightedFocus = value
            recordedCount += 1
        } catch {
            // Best-effort, like the mood log; the button just doesn't confirm.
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
        withTransaction(transaction) {
            highlighted = nil
            highlightedFocus = nil
        }
    }

    /// Orange for unfocused, gray at 0, blue for focused: not the mood's
    /// colors, so the two halves can't be mistaken for each other.
    private static func focusColor(for value: Int) -> Color {
        switch value {
        case ..<0: return .orange
        case 0: return .gray
        default: return .blue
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
