import SwiftUI
import TimecardKit

/// The timer-management sheet, reached from the **Edit** button.
///
/// It is *scoped to the folder you were browsing when you tapped Edit*: it lists
/// that folder's immediate children — its subfolders and the timers directly in
/// it, interleaved — and lets you reorder them, recolor/rename the timers, delete
/// timers, and add new ones into this folder. Crucially, a folder is a first-class
/// row you can drag anywhere in the order, rather than always sorting ahead of the
/// timers; to reorder a subfolder's *own* contents, open it on the home screen and
/// tap Edit there. Folders are still expressed in a timer's name using "/" (e.g.
/// `Work/Meetings/Standup`); typing a path into a name is how you move a timer
/// between folders. All edits go straight to the ``TimecardStore``, which persists
/// them immediately.
struct EditTimersView: View {
    @EnvironmentObject private var store: TimecardStore
    @Environment(\.dismiss) private var dismiss

    /// The folder being edited (empty = root). New timers are pre-filled into it,
    /// and reordering is scoped to its immediate children.
    let folder: [String]

    /// Text for the "add timer" field.
    @State private var newTimerName: String

    init(folder: [String] = []) {
        self.folder = folder
        // Seed the add field with the current folder prefix, e.g. "Work/Meetings/".
        _newTimerName = State(initialValue: Self.prefix(for: folder))
    }

    /// The folder's immediate children, interleaved, in their current order.
    private var items: [FolderItem] { store.contents(ofFolder: folder).items }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(items) { item in
                        row(for: item)
                            // Folders aren't swipe-deletable (that would delete
                            // everything inside); only timers are.
                            .deleteDisabled(item.isFolder)
                    }
                    .onDelete(perform: deleteItems)
                    .onMove { source, destination in
                        store.moveItems(inFolder: folder, fromOffsets: source, toOffset: destination)
                    }
                } header: {
                    Text(folder.isEmpty ? "Timers" : folder.joined(separator: " › "))
                } footer: {
                    Text("Tap Edit, then drag to reorder timers and folders in this folder. Swipe a timer to delete it. Use “/” in a name to nest into a subfolder, e.g. Work/Meetings/Standup.")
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
            .navigationTitle(folder.isEmpty ? "Edit Timers" : "Edit \(folder.last ?? "")")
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

    /// One reorderable row: a folder summary or an editable timer.
    @ViewBuilder
    private func row(for item: FolderItem) -> some View {
        switch item {
        case .subfolder(let name):
            FolderEditRow(name: name, itemCount: store.contents(ofFolder: folder + [name]).items.count)
        case .timer(let timer):
            TimerEditRow(
                timer: timer,
                onRename: { store.renameTimer(timer.id, to: $0) },
                onRecolor: { store.setColor(timer.id, to: $0) }
            )
        }
    }

    private var trimmedNewName: String {
        newTimerName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The "Folder/Sub/" prefix that seeds the add field for `folder`.
    private static func prefix(for folder: [String]) -> String {
        folder.isEmpty ? "" : folder.joined(separator: "/") + "/"
    }

    private func addTimer() {
        guard !trimmedNewName.isEmpty else { return }
        store.addTimer(name: trimmedNewName)
        // Reset back to the folder prefix so you can add several in a row.
        newTimerName = Self.prefix(for: folder)
    }

    /// Deletes the swiped rows. Folder rows are `deleteDisabled`, so in practice
    /// only timer items reach here; the guard keeps it safe regardless.
    private func deleteItems(at offsets: IndexSet) {
        for index in offsets {
            if case .timer(let timer) = items[index] {
                store.removeTimer(timer.id)
            }
        }
    }
}

/// A non-editable, draggable summary row for a subfolder in the Edit list. It
/// reorders like any other item; to edit what's *inside* it, open the folder on
/// the home screen and tap Edit there.
private struct FolderEditRow: View {
    let name: String
    let itemCount: Int

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.fill")
                .foregroundStyle(.tint)
            Text(name)
            Spacer(minLength: 8)
            Text("^[\(itemCount) item](inflect: true)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("edit-folder-\(name)")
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
        .accessibilityIdentifier("edit-timer-\(timer.displayName)")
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
