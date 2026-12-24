import SwiftUI
import TimecardKit

extension MedLog {
    /// The app's med log. UI tests get a throwaway file so they never touch
    /// real data.
    static let shared: MedLog = UITestSupport.isRunning
        ? MedLog(url: FileManager.default.temporaryDirectory
            .appendingPathComponent("UITest-Meds-\(UUID().uuidString).csv"))
        : .documentsLog()
}

/// The med page: pulled down over everything from Home's header, and swiped up
/// (or closed with the handle at the bottom) to go back.
///
/// One button per dose (``MedLog/doses``); a tap appends that dose and the
/// time to `Timecard-Meds.csv`. Unlike the mood page it *does* show what was
/// recorded last, because that is the thing to check ("did I take it?") and to
/// correct: the most recent entry can be deleted or given a different date and
/// time. Older entries are not shown or editable here.
struct MedView: View {
    /// Returns to Home.
    let onClose: () -> Void

    private let log = MedLog.shared
    /// The most recent entry, as stored.
    @State private var last: MedEntry?
    /// Bumped on every successful record, to fire the haptic.
    @State private var recordedCount = 0
    @State private var isConfirmingDelete = false
    /// A write that failed, to tell the user about.
    @State private var failure: String?

    var body: some View {
        VStack(spacing: 20) {
            Text("Meds")
                .font(.title2.weight(.semibold))
                .padding(.top, 8)

            HStack(spacing: 12) {
                ForEach(MedLog.doses, id: \.self) { dose in
                    Button {
                        record(dose)
                    } label: {
                        Text("\(dose) mg")
                            .font(.title2.weight(.semibold).monospacedDigit())
                            .frame(maxWidth: .infinity, minHeight: 96)
                            .background(Color.accentColor.opacity(0.18))
                            .foregroundStyle(Color.primary)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(Color.accentColor.opacity(0.5), lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("med-\(dose)")
                }
            }

            lastEntryCard

            Spacer(minLength: 0)

            Button(action: onClose) {
                VStack(spacing: 4) {
                    Image(systemName: "chevron.compact.up")
                        .font(.title)
                    Text("Swipe up to go back")
                        .font(.footnote)
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to timers")
            .accessibilityIdentifier("med-close")
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground).ignoresSafeArea())
        .contentShape(Rectangle())
        // Swipe up anywhere on the page to go back.
        .simultaneousGesture(
            DragGesture(minimumDistance: 30).onEnded { value in
                let vertical = value.translation.height, horizontal = value.translation.width
                if vertical < -60, abs(vertical) > abs(horizontal) { onClose() }
            }
        )
        .sensoryFeedback(.success, trigger: recordedCount)
        .onAppear { last = log.lastEntry() }
        .confirmationDialog("Delete this entry?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete Entry", role: .destructive, action: deleteLast)
            Button("Cancel", role: .cancel) {}
        }
        .alert(
            "Couldn't Save",
            isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
    }

    /// The most recent entry, with its time editable and a delete button.
    @ViewBuilder
    private var lastEntryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Most recent")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            if let last {
                Text("\(last.doseMilligrams) mg")
                    .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                    .accessibilityIdentifier("med-last-dose")
                DatePicker(
                    "Taken",
                    selection: Binding(get: { last.time }, set: { updateLast(time: $0) }),
                    in: ...Date(),
                    displayedComponents: [.date, .hourAndMinute]
                )
                .accessibilityIdentifier("med-last-time")
                Button(role: .destructive) {
                    isConfirmingDelete = true
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .accessibilityIdentifier("med-last-delete")
            } else {
                Text("Nothing recorded yet")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("med-none")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemBackground))
        )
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
