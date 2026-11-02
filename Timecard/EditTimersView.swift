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
/// between folders.
///
/// **Color** belongs to a *top-level group* — a top-level folder or a root
/// timer — and every timer inherits its top-level folder's color. So at the root
/// each folder/root-timer row has an editable color well; inside a folder, a
/// "Folder color" control at the top edits the (top-level) folder's color while
/// the rows show their inherited color as a read-only swatch.
///
/// All edits go straight to the ``TimecardStore``, which persists them immediately.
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
                // Inside a folder, color is inherited from the top-level folder;
                // offer that one editable control here (the rows below are
                // read-only swatches).
                if let key = folder.first {
                    Section {
                        ColorPicker(selection: topLevelColorBinding(key), supportsOpacity: false) {
                            Label("\(key) color", systemImage: "paintpalette.fill")
                        }
                        .accessibilityIdentifier("edit-group-color-\(key)")
                    } footer: {
                        Text("Every timer in “\(key)” shares this color.")
                    }
                }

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
                    Text(folder.isEmpty
                         ? "Each top-level folder and root timer has its own color; timers inside a folder inherit it. Tap Edit, then drag to reorder. Swipe a timer to delete it. Use “/” in a name to nest into a subfolder."
                         : "Tap Edit, then drag to reorder. Swipe a timer to delete it. Colors are inherited from the folder above.")
                }

                Section {
                    HStack {
                        TextField("Name or Folder/Name", text: $newTimerName)
                            .autocorrectionDisabled()
                            .onSubmit(addTimer)
                        Button("Add", action: addTimer)
                            .disabled(!store.canAddTimer(named: newTimerName))
                    }
                } header: {
                    Text("Add Timer")
                } footer: {
                    if store.timerExists(atPath: newTimerName) {
                        Text("A timer named “\(TimerPath(newTimerName).rawValue)” already exists.")
                            .foregroundStyle(.red)
                    } else if store.folderExists(atPath: newTimerName),
                              TimerPath(newTimerName).components != folder {
                        // (Just this folder's own prefix is the untouched default:
                        // Add is disabled, but no message is needed.)
                        Text("“\(TimerPath(newTimerName).rawValue)” is a folder. Add a timer name after it.")
                            .foregroundStyle(.red)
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

    /// Whether rows at this level own an editable color. Only top-level groups
    /// (the rows shown at the root) do; deeper rows inherit and are read-only.
    private var rowsAreColorEditable: Bool { folder.isEmpty }

    /// One reorderable row: a folder summary or an editable timer. Color wells are
    /// editable only at the root (top-level groups); deeper rows show the
    /// inherited color read-only.
    @ViewBuilder
    private func row(for item: FolderItem) -> some View {
        switch item {
        case .subfolder(let name):
            let childPath = folder + [name]
            FolderEditRow(
                name: name,
                color: store.color(forPath: childPath.joined(separator: "/")),
                onRecolor: rowsAreColorEditable ? { store.setTopLevelColor(name, to: $0) } : nil
            )
        case .timer(let timer):
            TimerEditRow(
                timer: timer,
                color: store.color(for: timer),
                onRename: { store.renameTimer(timer.id, to: $0) },
                isTaken: { store.timerExists(atPath: $0, excluding: timer.id) },
                // A root timer owns its color (keyed by its name); a foldered one
                // inherits and isn't editable here.
                onRecolor: rowsAreColorEditable ? { store.setTopLevelColor(timer.name, to: $0) } : nil
            )
        }
    }

    /// Two-way bridge from a top-level group's stored color to a `ColorPicker`.
    private func topLevelColorBinding(_ key: String) -> Binding<Color> {
        Binding(
            get: { Color(store.topLevelColor(key)) },
            set: { store.setTopLevelColor(key, to: TimerColor($0)) }
        )
    }

    /// The "Folder/Sub/" prefix that seeds the add field for `folder`.
    private static func prefix(for folder: [String]) -> String {
        folder.isEmpty ? "" : folder.joined(separator: "/") + "/"
    }

    private func addTimer() {
        // Also guards Return in the field, which bypasses the disabled button.
        guard store.canAddTimer(named: newTimerName) else { return }
        store.addTimer(name: newTimerName)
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

/// The leading color element of an Edit row: an editable `ColorPicker` when
/// `onRecolor` is set (a top-level group), otherwise a read-only swatch showing
/// the inherited color.
private struct GroupColorControl: View {
    let color: TimerColor
    var onRecolor: ((TimerColor) -> Void)?

    var body: some View {
        if let onRecolor {
            ColorPicker(
                "Color",
                selection: Binding(get: { Color(color) }, set: { onRecolor(TimerColor($0)) }),
                supportsOpacity: false
            )
            .labelsHidden()
        } else {
            Circle()
                .fill(Color(color))
                .frame(width: 22, height: 22)
                .overlay(Circle().strokeBorder(Color(.separator), lineWidth: 0.5))
                .accessibilityHidden(true)
        }
    }
}

/// A draggable summary row for a subfolder in the Edit list. At the root its
/// color is editable (it's a top-level group); deeper, it shows the inherited
/// color read-only. To edit what's *inside* it, open the folder on the home
/// screen and tap Edit there.
private struct FolderEditRow: View {
    let name: String
    let color: TimerColor
    var onRecolor: ((TimerColor) -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            GroupColorControl(color: color, onRecolor: onRecolor)
            Image(systemName: "folder.fill")
                .foregroundStyle(Color(color))
            Text(name)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("edit-folder-\(name)")
    }
}

/// One timer row: a color element plus the name field. The in-progress name is
/// held in local state so the field can be cleared and retyped freely; each
/// change is pushed to the store, which ignores blank names (so a button never
/// ends up with an empty label) and names another timer already has. While the
/// typed name is taken the row says so, and leaving the field reverts it to the
/// timer's actual name. The color is editable only for a root timer
/// (a top-level group); a foldered timer inherits its folder's color, shown as a
/// read-only swatch.
private struct TimerEditRow: View {
    let timer: TimerDefinition
    let color: TimerColor
    let onRename: (String) -> Void
    /// Whether a name belongs to some *other* timer.
    let isTaken: (String) -> Bool
    var onRecolor: ((TimerColor) -> Void)?

    @State private var name: String
    @FocusState private var isFocused: Bool

    init(
        timer: TimerDefinition,
        color: TimerColor,
        onRename: @escaping (String) -> Void,
        isTaken: @escaping (String) -> Bool,
        onRecolor: ((TimerColor) -> Void)?
    ) {
        self.timer = timer
        self.color = color
        self.onRename = onRename
        self.isTaken = isTaken
        self.onRecolor = onRecolor
        _name = State(initialValue: timer.name)
    }

    var body: some View {
        HStack(spacing: 12) {
            GroupColorControl(color: color, onRecolor: onRecolor)
            VStack(alignment: .leading, spacing: 2) {
                TextField("Folder/Name", text: $name)
                    .autocorrectionDisabled()
                    .focused($isFocused)
                    .onChange(of: name) { _, newValue in
                        onRename(newValue)
                    }
                if isTaken(name) {
                    Text("Another timer already has this name.")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        // Don't leave the field showing a name the store refused.
        .onChange(of: isFocused) { _, focused in
            if !focused, isTaken(name) { name = timer.name }
        }
        .accessibilityIdentifier("edit-timer-\(timer.displayName)")
    }
}

#Preview {
    EditTimersView()
        .environmentObject(TimecardStore.previewStore(running: false))
}
