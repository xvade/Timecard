import SwiftUI
import TimecardKit

extension MiscLog {
    /// The app's misc log. UI tests get a throwaway file so they never touch
    /// real data.
    static let shared: MiscLog = UITestSupport.isRunning
        ? MiscLog(url: UITestSupport.logURL("Misc"))
        : .documentsLog()
}

/// The misc page: the med page's opposite. It is pulled up over everything by
/// swiping up on Home's header, and swiped down (or closed with the handle at
/// the top) to go back.
///
/// One button; a tap appends the time to `Timecard-Misc.csv`. What a press
/// means is up to the user. Like the med page it shows the most recent entry,
/// which can be deleted or given a different date and time; older entries are
/// not shown or editable here. The page itself is ``TrackingPage``.
struct MiscView: View {
    /// Returns to Home.
    let onClose: () -> Void

    private let log = MiscLog.shared
    /// The most recent entry, as stored.
    @State private var last: MiscEntry?
    /// Bumped on every successful record, to fire the haptic.
    @State private var recordedCount = 0
    /// A write that failed, to tell the user about.
    @State private var failure: String?

    var body: some View {
        TrackingPage(
            title: "Misc",
            idPrefix: "misc",
            returnEdge: .bottom,
            timeLabel: "Recorded",
            last: last.map { .init(headline: nil, time: $0.time) },
            failure: $failure,
            onChangeTime: updateLast(time:),
            onDelete: deleteLast,
            onClose: onClose
        ) {
            Button(action: record) {
                TrackingButtonLabel(text: "Record")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("misc-record")
        }
        .sensoryFeedback(.success, trigger: recordedCount)
        .onAppear { last = log.lastEntry() }
    }

    private func record() {
        do {
            try log.append(MiscEntry(time: Date()))
            last = log.lastEntry()
            recordedCount += 1
        } catch {
            failure = error.localizedDescription
        }
    }

    private func updateLast(time: Date) {
        do {
            try log.updateLast(time: time)
            // Moved before an earlier press, it is no longer the most recent.
            last = log.lastEntry()
        } catch {
            failure = error.localizedDescription
        }
    }

    private func deleteLast() {
        do {
            try log.removeLast()
            last = log.lastEntry()
        } catch {
            failure = error.localizedDescription
        }
    }
}

#Preview {
    MiscView(onClose: {})
}
