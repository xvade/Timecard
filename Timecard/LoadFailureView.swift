import SwiftUI
import TimecardKit

/// Shown instead of the app's normal screens while its data file can't be read
/// (``TimecardStore/loadError``).
///
/// The app used to open empty in this situation and then save that emptiness
/// over the real file. Now nothing is shown and nothing is saved until the file
/// is readable again — the app retries by itself whenever it becomes active or
/// the device is unlocked — or the user decides what to do: try again, restore a
/// backup, or start empty. The last two keep the unreadable file under a new
/// name rather than destroying it.
struct LoadFailureView: View {
    @EnvironmentObject private var store: TimecardStore
    let error: Error

    @State private var isImportingBackup = false
    @State private var isConfirmingStartEmpty = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.orange)
                    .padding(.top, 48)
                Text("Couldn't Read Your Data")
                    .font(.title2.weight(.semibold))
                Text("Timecard couldn't read its data file, so it isn't showing anything — and it won't save anything over the file. Your data is still where it was.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                // The actual error, selectable, so it can be reported.
                VStack(alignment: .leading, spacing: 6) {
                    Text(error.localizedDescription)
                        .font(.footnote)
                    Text(String(describing: error))
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(8)
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityIdentifier("load-failure-detail")

                Button {
                    store.reload()
                } label: {
                    Text("Try Again").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button {
                    isImportingBackup = true
                } label: {
                    Text("Restore from Backup…").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button(role: .destructive) {
                    isConfirmingStartEmpty = true
                } label: {
                    Text("Start Empty…").frame(maxWidth: .infinity)
                }
                .controlSize(.large)
            }
            .padding(.horizontal, 24)
        }
        .accessibilityIdentifier("load-failure")
        .restoreFromBackup(isPresented: $isImportingBackup)
        .alert("Start With No Data?", isPresented: $isConfirmingStartEmpty) {
            Button("Cancel", role: .cancel) {}
            Button("Start Empty", role: .destructive) {
                store.startEmpty()
            }
        } message: {
            Text("Timecard will start with no timers or history. The file it couldn't read is kept, renamed “timecard-unreadable-…”, in Files › On My iPhone › Timecard.")
        }
    }
}

#Preview {
    LoadFailureView(error: CocoaError(.fileReadNoPermission))
        .environmentObject(TimecardStore.previewStore(running: false))
}
