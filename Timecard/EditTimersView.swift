import SwiftUI
import TimecardKit

/// The timer-management sheet, reached from the **Edit** button.
///
/// Lets the user add, rename, delete, reorder, recolor, and organize timers into
/// folders. Folders are expressed in the name itself using "/" (e.g.
/// `Work/Meetings/Standup`); editing a timer's path here is how you move it
/// between folders. All edits go straight to the ``TimecardStore``, which
/// persists them immediately.
struct EditTimersView: View {
    @EnvironmentObject private var store: TimecardStore
    @Environment(\.dismiss) private var dismiss

    /// Folder to pre-fill new timers into (the folder being browsed on the home
    /// screen), so adding while inside a folder keeps them there.
    let defaultFolder: [String]

    /// Text for the "add timer" field.
    @State private var newTimerName: String

    init(defaultFolder: [String] = []) {
        self.defaultFolder = defaultFolder
        // Seed the add field with the current folder prefix, e.g. "Work/Meetings/".
        let prefix = defaultFolder.isEmpty
            ? ""
            : defaultFolder.joined(separator: "/") + "/"
        _newTimerName = State(initialValue: prefix)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.timers) { timer in
                        TimerEditRow(
                            timer: timer,
                            onRename: { store.renameTimer(timer.id, to: $0) },
                            onRecolor: { store.setColor(timer.id, to: $0) }
                        )
                    }
                    .onDelete(perform: deleteTimers)
                    .onMove { source, destination in
                        store.moveTimers(fromOffsets: source, toOffset: destination)
                    }
                } header: {
                    Text("Timers")
                } footer: {
                    Text("Use “/” to put a timer in a folder, e.g. Work/Meetings/Standup. Swipe to delete; tap Edit to reorder.")
                }

                Section("Add Timer") {
                    HStack {
                        TextField("Name or Folder/Name", text: $newTimerName)
                            .autocorrectionDisabled()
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
        // Reset back to the folder prefix so you can add several in a row.
        newTimerName = defaultFolder.isEmpty ? "" : defaultFolder.joined(separator: "/") + "/"
    }

    private func deleteTimers(at offsets: IndexSet) {
        for index in offsets {
            store.removeTimer(store.timers[index].id)
        }
    }
}

/// One editable row: a color well plus the name field. The in-progress name is
/// held in local state so the field can be cleared and retyped freely; each
/// change is pushed to the store, which ignores blank names (so a button never
/// ends up with an empty label). The color well opens the system color picker
/// for fully custom colors.
private struct TimerEditRow: View {
    let timer: TimerDefinition
    let onRename: (String) -> Void
    let onRecolor: (TimerColor) -> Void

    @State private var name: String

    init(
        timer: TimerDefinition,
        onRename: @escaping (String) -> Void,
        onRecolor: @escaping (TimerColor) -> Void
    ) {
        self.timer = timer
        self.onRename = onRename
        self.onRecolor = onRecolor
        _name = State(initialValue: timer.name)
    }

    var body: some View {
        HStack(spacing: 12) {
            ColorPicker("Timer color", selection: colorBinding, supportsOpacity: false)
                .labelsHidden()
            TextField("Folder/Name", text: $name)
                .autocorrectionDisabled()
                .onChange(of: name) { _, newValue in
                    onRename(newValue)
                }
        }
    }

    /// Bridges the timer's stored color to the `ColorPicker`'s `Color` binding.
    private var colorBinding: Binding<Color> {
        Binding(
            get: { Color(timer.color) },
            set: { onRecolor(TimerColor($0)) }
        )
    }
}

#Preview {
    EditTimersView()
        .environmentObject(TimecardStore.previewStore(running: false))
}
