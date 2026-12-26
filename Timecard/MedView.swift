import SwiftUI
import TimecardKit

extension MedLog {
    /// The app's med log. UI tests get a throwaway file so they never touch
    /// real data.
    static let shared: MedLog = UITestSupport.isRunning
        ? MedLog(url: UITestSupport.logURL("Meds"))
        : .documentsLog()
}

/// The med page: pulled down over everything from Home's header, and swiped up
/// (or closed with the handle at the bottom) to go back.
///
/// One button per dose (``MedLog/doses``); a tap appends that dose and the
/// time to `Timecard-Meds.csv`. Unlike the mood page it *does* show what was
/// recorded last, because that is the thing to check ("did I take it?") and to
/// correct: the most recent entry can be deleted or given a different date and
/// time. Older entries are not shown or editable here. The page itself is
/// ``TrackingPage``, shared with ``MiscView``.
struct MedView: View {
    /// Returns to Home.
    let onClose: () -> Void

    private let log = MedLog.shared
    /// The most recent entry, as stored.
    @State private var last: MedEntry?
    /// Bumped on every successful record, to fire the haptic.
    @State private var recordedCount = 0
    /// A write that failed, to tell the user about.
    @State private var failure: String?

    var body: some View {
        TrackingPage(
            title: "Meds",
            idPrefix: "med",
            returnEdge: .top,
            timeLabel: "Taken",
            last: last.map { .init(headline: ("\($0.doseMilligrams) mg", "med-last-dose"), time: $0.time) },
            failure: $failure,
            onChangeTime: updateLast(time:),
            onDelete: deleteLast,
            onClose: onClose
        ) {
            HStack(spacing: 12) {
                ForEach(MedLog.doses, id: \.self) { dose in
                    Button {
                        record(dose)
                    } label: {
                        TrackingButtonLabel(text: "\(dose) mg")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("med-\(dose)")
                }
            }
        }
        .sensoryFeedback(.success, trigger: recordedCount)
        .onAppear { last = log.lastEntry() }
    }

    private func record(_ dose: Int) {
        do {
            try log.append(MedEntry(time: Date(), doseMilligrams: dose))
            last = log.lastEntry()
            recordedCount += 1
        } catch {
            failure = error.localizedDescription
        }
    }

    private func updateLast(time: Date) {
        do {
            try log.updateLast(time: time)
            // Moved before an earlier dose, it is no longer the most recent.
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
    MedView(onClose: {})
}
