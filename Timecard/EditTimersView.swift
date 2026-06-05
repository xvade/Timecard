import SwiftUI
import TimecardKit

/// The timer-management sheet, reached from the **Edit** button.
///
/// Lets the user add, rename, delete, and reorder timers. All edits go straight
/// to the ``TimecardStore``, which persists them immediately.
struct EditTimersView: View {
    @EnvironmentObject private var store: TimecardStore
    @Environment(\.dismiss) private var dismiss

    /// Text for the "add timer" field.
    @State private var newTimerName = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.timers) { timer in
                        TimerEditRow(timer: timer) { newName in
                            store.renameTimer(timer.id, to: newName)
                        }
                    }
                    .onDelete(perform: deleteTimers)
                    .onMove { source, destination in
                        store.moveTimers(fromOffsets: source, toOffset: destination)
                    }
                } header: {
                    Text("Timers")
                } footer: {
                    if store.timers.isEmpty {
                        Text("Add a timer below to get started.")
                    } else {
                        Text("Swipe a timer to delete it, or use Edit to reorder.")
                    }
                }

                Section("Add Timer") {
                    HStack {
                        TextField("Name", text: $newTimerName)
                            .onSubmit(addTimer)
                        Button("Add", action: addTimer)
                            .disabled(trimmedNewName.isEmpty)
                    }
                }
            }
            .navigationTitle("Edit Timers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    EditButton()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var trimmedNewName: String {
        newTimerName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func addTimer() {
        guard !trimmedNewName.isEmpty else { return }
        store.addTimer(name: trimmedNewName)
        newTimerName = ""
    }

    private func deleteTimers(at offsets: IndexSet) {
        for index in offsets {
            store.removeTimer(store.timers[index].id)
        }
    }
}

/// One editable row. Holds the in-progress name in local state so the field can
/// be cleared and retyped freely; each change is pushed to the store, which
/// ignores blank names (so a button never ends up with an empty label).
private struct TimerEditRow: View {
    let timer: TimerDefinition
    let onRename: (String) -> Void

    @State private var name: String

    init(timer: TimerDefinition, onRename: @escaping (String) -> Void) {
        self.timer = timer
        self.onRename = onRename
        _name = State(initialValue: timer.name)
    }

    var body: some View {
        TextField("Name", text: $name)
            .onChange(of: name) { _, newValue in
                onRename(newValue)
            }
    }
}

#Preview {
    EditTimersView()
        .environmentObject(TimecardStore.previewStore(running: false))
}
