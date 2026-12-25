import SwiftUI
import TimecardKit

/// The timer-management sheet, reached from the **Edit** button: an editor for
/// the and-or tree the timers are stored in.
///
/// It opens on *what you were browsing when you tapped Edit* — the top level, a
/// folder, or the choice an "and" node had got to — and lists that node's
/// children in order. Every row can be dragged to reorder (the order here is the
/// order on Home, first row leftmost), swiped to delete, and renamed; a folder
/// row opens that folder's own page.
///
/// A folder is one of two kinds, chosen on its page:
/// - **Pick one** (an "or" node): tapping it on Home shows what is in it.
/// - **Pick one from each** (an "and" node): its children are lists, and
///   tapping it on Home asks for a pick from each list in turn, top row first.
///   Each combination picked becomes its own timer, listed under "Timers made
///   so far".
///
/// Outside "pick one from each" folders, timers are still named by path: typing
/// `Work/Meetings/Standup` into a name moves the timer, creating folders as
/// needed. Inside one, what you add are *options* and *lists*, by plain name.
///
/// **Color** belongs to a *top-level group* — a top-level folder or a root
/// timer — and everything under it inherits that color. So at the top level
/// each row has an editable color well; deeper, a single control at the top of
/// the page edits the top-level folder's color and the rows show it read-only.
///
/// All edits go straight to the ``TimecardStore``, which persists them immediately.
struct EditTimersView: View {
    @EnvironmentObject private var store: TimecardStore
    @Environment(\.dismiss) private var dismiss

    /// The node the sheet opens on (`nil` = the top level).
    let nodeID: UUID?

    /// The folders opened from there, by row.
    @State private var opened: [UUID] = []

    init(nodeID: UUID? = nil) {
        self.nodeID = nodeID
    }

    var body: some View {
        NavigationStack(path: $opened) {
            EditNodePage(nodeID: nodeID, isFirstPage: true, onDone: { dismiss() })
                .navigationDestination(for: UUID.self) { id in
                    EditNodePage(nodeID: id, isFirstPage: false, onDone: { dismiss() })
                }
        }
    }
}

/// One page of the editor: the children of one node.
private struct EditNodePage: View {
    @EnvironmentObject private var store: TimecardStore

    /// The node whose children are listed (`nil` = the top level).
    let nodeID: UUID?
    /// The page the sheet opened on has no back button, so its Edit (reorder)
    /// button sits on the left, where it always was.
    let isFirstPage: Bool
    let onDone: () -> Void

    // The text of the add fields is not kept here: each field holds its own
    // (see ``AddField``), so that typing redraws that one row and not this
    // whole page with every row on it.

    /// A list name waiting for the "Add Another List?" confirmation.
    @State private var pendingListName: String?
    /// Bumped to empty the add-folder / add-list field from outside it (after a
    /// confirmed list has been added).
    @State private var groupFieldGeneration = 0
    /// A folder swiped for deletion, waiting for confirmation.
    @State private var groupToDelete: TimerNode?
    /// A change of kind that would make timers disappear, waiting for confirmation.
    @State private var pendingKind: TimerNode.Kind?
    /// Whether adding a list is waiting for confirmation (it changes what a
    /// complete pick is for the timers already made).
    @State private var isConfirmingNewList = false

    // MARK: What this page is about

    private var node: TimerNode? { nodeID.flatMap { store.tree.node($0) } }
    private var lineage: [TimerNode] { nodeID.flatMap { store.tree.lineage(of: $0) } ?? [] }
    /// The labels from the top of the tree down to this node.
    private var labels: [String] { lineage.map(\.label) }
    private var children: [TimerNode] { store.tree.children(of: nodeID) }
    private var isAnd: Bool { node?.kind == .and }
    /// Whether this node is, or sits inside, a "pick one from each" folder —
    /// where a leaf is an option to pick, not a timer by itself.
    private var isInsideAnd: Bool { lineage.contains { $0.kind == .and } }
    /// The timers named under this node. Under a "pick one from each" folder
    /// these are the combinations made so far.
    private var timersHere: [TimerDefinition] {
        guard !labels.isEmpty, !lineage.dropLast().contains(where: { $0.kind == .and }) else { return [] }
        return store.timers.filter {
            let components = $0.path.components
            return components.count > labels.count && Array(components.prefix(labels.count)) == labels
        }
    }

    var body: some View {
        Group {
            if nodeID != nil, node == nil {
                // Deleted or restored away while this page was open.
                ContentUnavailableView("No Longer Here", systemImage: "questionmark.folder")
            } else {
                list
            }
        }
        .navigationTitle(node.map { "Edit \($0.label)" } ?? "Edit Timers")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isFirstPage {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !isFirstPage { EditButton() }
                Button("Done", action: onDone)
            }
        }
        .alert(
            "Delete “\(groupToDelete?.label ?? "")”?",
            isPresented: Binding(get: { groupToDelete != nil }, set: { if !$0 { groupToDelete = nil } }),
            presenting: groupToDelete
        ) { group in
            Button("Delete", role: .destructive) { store.removeNode(group.id) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Everything in it goes too. "
                 + (isAnd && !timersHere.isEmpty
                    ? "With one list fewer, the \(timersHere.count) timer(s) made through “\(node?.label ?? "")” no longer match and go away. "
                    : "")
                 + "Time already recorded stays in History.")
        }
        .alert("Add Another List?", isPresented: $isConfirmingNewList) {
            Button("Add List") {
                if let name = pendingListName, addGroup(named: name, confirmed: true) {
                    groupFieldGeneration += 1
                }
                pendingListName = nil
            }
            Button("Cancel", role: .cancel) { pendingListName = nil }
        } message: {
            Text("With one more list to pick from, the \(timersHere.count) timer(s) already made through “\(node?.label ?? "")” no longer match and go away (removing the list brings them back). Time already recorded stays in History.")
        }
        .alert(
            pendingKind == .and ? "Make the Timers Options?" : "Go Back to Picking One?",
            isPresented: Binding(get: { pendingKind != nil }, set: { if !$0 { pendingKind = nil } }),
            presenting: pendingKind
        ) { kind in
            Button("Change") {
                if let node { store.setNodeKind(node.id, to: kind) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { kind in
            let count = timersHere.count
            Text(kind == .and
                 ? "The \(count) timer(s) in “\(node?.label ?? "")” become options to pick from instead of timers. Time already recorded stays in History, and changing back brings the timers back."
                 : "The \(count) timer(s) made by picking through “\(node?.label ?? "")” go away. Time already recorded stays in History, and changing back brings them back.")
        }
    }

    private var list: some View {
        List {
            if let node {
                nodeSection(node)
            }

            Section {
                ForEach(children) { child in
                    row(for: child)
                }
                .onDelete(perform: deleteChildren)
                .onMove { source, destination in
                    store.moveChildren(of: nodeID, fromOffsets: source, toOffset: destination)
                }
            } header: {
                Text(childrenHeader)
            } footer: {
                Text(childrenFooter)
            }

            if isAnd {
                madeTimersSection
            }

            if isAnd {
                addGroupSection(title: "Add List", placeholder: "List name", button: "Add List",
                                footer: "A list is one thing to pick: add one for the classes, another for what you do in them.")
            } else if isInsideAnd {
                addOptionSection
                addGroupSection(title: "Add Folder", placeholder: "Folder name", button: "Add Folder",
                                footer: "A folder groups some of the options under one button.")
            } else {
                addTimerSection
                addGroupSection(title: "Add Folder", placeholder: "Folder name", button: "Add Folder",
                                footer: "Open the new folder to add timers to it, or to make it ask for one pick from each of several lists.")
            }
        }
    }

    private var childrenHeader: String {
        if isAnd { return "Lists, in the order they are asked" }
        return labels.isEmpty ? "Timers" : labels.joined(separator: " › ")
    }

    private var childrenFooter: String {
        if isAnd {
            return "Tapping “\(node?.label ?? "")” on Home asks for one pick from each of these, top first. Tap Edit, then drag to change the order."
        }
        if isInsideAnd {
            return "These are the options to pick from, first row first. Tap Edit, then drag to reorder. Swipe to delete."
        }
        return labels.isEmpty
            ? "Each top-level folder and root timer has its own color; timers inside a folder inherit it. Tap Edit, then drag to reorder. Swipe to delete. Tap a folder to open it. Use “/” in a name to nest into a subfolder."
            : "Tap Edit, then drag to reorder. Swipe to delete. Tap a folder to open it. Colors are inherited from the folder above."
    }

    // MARK: The node itself

    /// Name, kind and (shared) color of the folder this page is about.
    @ViewBuilder
    private func nodeSection(_ node: TimerNode) -> some View {
        Section {
            NodeNameField(
                label: node.label,
                onRename: { store.renameNode(node.id, to: $0) },
                isUsable: { store.canUseLabel($0, forGroup: true, under: lineage.dropLast().last?.id, excluding: node.id) }
            )
            .accessibilityIdentifier("edit-node-name")

            Picker("When tapped", selection: kindBinding(node)) {
                Text("Pick one").tag(TimerNode.Kind.or)
                Text("Pick one from each").tag(TimerNode.Kind.and)
            }
            .accessibilityIdentifier("edit-node-kind")

            if let key = labels.first {
                StoredColorPicker(color: store.topLevelColor(key)) {
                    store.setTopLevelColor(key, to: $0)
                } label: {
                    Label("\(key) color", systemImage: "paintpalette.fill")
                }
                .accessibilityIdentifier("edit-group-color-\(key)")
            }
        } footer: {
            if let key = labels.first {
                Text((node.kind == .and
                      ? "Tapping this asks for one pick from each list below; every combination is its own timer. "
                      : "Tapping this shows what is in it, to pick one. ")
                     + "Everything in “\(key)” shares its color.")
            }
        }
    }

    private func kindBinding(_ node: TimerNode) -> Binding<TimerNode.Kind> {
        Binding(
            get: { node.kind },
            set: { requestKind($0, for: node) }
        )
    }

    /// Changes the folder's kind. A folder of folders becomes "pick one from
    /// each" keeping all of its timers; any other change that would make timers
    /// disappear asks first.
    private func requestKind(_ kind: TimerNode.Kind, for node: TimerNode) {
        guard kind != node.kind else { return }
        if kind == .and, store.canConvertFolderToAnd(node.id) {
            store.convertFolderToAnd(node.id)
        } else if timersHere.isEmpty {
            store.setNodeKind(node.id, to: kind)
        } else {
            pendingKind = kind
        }
    }

    // MARK: Rows

    /// Whether rows at this level own an editable color. Only top-level groups
    /// (the rows shown at the top level) do; deeper rows inherit and are read-only.
    private var rowsAreColorEditable: Bool { nodeID == nil }

    /// One reorderable row: a folder (opens its own page), an editable timer, or
    /// an option of a "pick one from each" folder.
    @ViewBuilder
    private func row(for child: TimerNode) -> some View {
        let topKey = labels.first ?? child.label
        if child.isGroup {
            // The color well sits beside the link, not inside it, so it keeps
            // its own taps.
            HStack(spacing: 12) {
                GroupColorControl(
                    color: store.topLevelColor(topKey),
                    onRecolor: rowsAreColorEditable ? { store.setTopLevelColor(child.label, to: $0) } : nil
                )
                NavigationLink(value: child.id) {
                    FolderEditLabel(
                        name: child.label,
                        detail: child.kind == .and ? "pick one from each" : nil
                    )
                }
            }
        } else if isInsideAnd {
            OptionEditRow(
                node: child,
                color: store.topLevelColor(topKey),
                onRename: { store.renameNode(child.id, to: $0) },
                isUsable: { store.canUseLabel($0, forGroup: false, under: nodeID, excluding: child.id) }
            )
        } else if let timer = store.timers.first(where: { $0.id == child.id }) {
            TimerEditRow(
                timer: timer,
                color: store.color(for: timer),
                onRename: { store.renameTimer(timer.id, to: $0) },
                problem: { name in
                    if store.timerExists(atPath: name, excluding: timer.id) {
                        return "Another timer already has this name."
                    }
                    if store.pathRunsThroughAndNode(name) {
                        return "A timer can't be moved into a “pick one from each” folder by name."
                    }
                    if !TimerPath(name).isEmpty, !store.canRenameTimer(timer.id, to: name) {
                        return "A folder already has this name."
                    }
                    return nil
                },
                // A root timer owns its color (keyed by its name); a foldered one
                // inherits and isn't editable here.
                onRecolor: rowsAreColorEditable ? { store.setTopLevelColor(timer.name, to: $0) } : nil
            )
        }
    }

    /// Deletes the swiped rows: a timer or an option at once, a folder after
    /// confirming (it takes everything inside with it).
    private func deleteChildren(at offsets: IndexSet) {
        let swiped = offsets.filter { children.indices.contains($0) }.map { children[$0] }
        for child in swiped {
            if child.isGroup {
                // An empty folder goes at once; otherwise, or when it is a list
                // that timers were made through, ask first.
                if child.children.isEmpty, !(isAnd && !timersHere.isEmpty) {
                    store.removeNode(child.id)
                } else {
                    groupToDelete = child
                }
            } else if isInsideAnd {
                store.removeNode(child.id)
            } else {
                store.removeTimer(child.id)
            }
        }
    }

    // MARK: Timers made through a "pick one from each" folder

    private var madeTimersSection: some View {
        let made = timersHere
        return Section {
            if made.isEmpty {
                Text("None yet")
                    .foregroundStyle(.secondary)
            }
            ForEach(made) { timer in
                Text(timer.path.components.dropFirst(labels.count).joined(separator: " › "))
                    .accessibilityIdentifier("edit-made-\(timer.displayName)")
            }
            .onDelete { offsets in
                for index in offsets where made.indices.contains(index) {
                    store.removeTimer(made[index].id)
                }
            }
        } header: {
            Text("Timers made so far")
        } footer: {
            Text("A timer appears here the first time you pick that combination. Swipe one to forget it; its recorded time stays in History.")
        }
    }

    // MARK: Adding

    /// The "Folder/Sub/" prefix that seeds the add field for this folder.
    private var pathPrefix: String {
        labels.isEmpty ? "" : labels.joined(separator: "/") + "/"
    }

    private var addTimerSection: some View {
        Section {
            // Seeded with this folder's path, e.g. "Work/Meetings/", and back
            // to it after each add, so several can be added in a row.
            AddField(
                placeholder: "Name or Folder/Name", button: "Add", seed: pathPrefix,
                canAdd: { store.canAddTimer(named: $0) },
                onAdd: { name in
                    store.addTimer(name: name)
                    return true
                },
                problem: { name in
                    if store.timerExists(atPath: name) {
                        return "A timer named “\(TimerPath(name).rawValue)” already exists."
                    }
                    // (Just this folder's own prefix is the untouched default:
                    // Add is disabled, but no message is needed.)
                    if store.folderExists(atPath: name), TimerPath(name).components != labels {
                        return "“\(TimerPath(name).rawValue)” is a folder. Add a timer name after it."
                    }
                    return nil
                }
            )
            .id(pathPrefix)     // the folder was renamed: start from its new path
        } header: {
            Text("Add Timer")
        }
    }

    private var addOptionSection: some View {
        Section {
            AddField(
                placeholder: "Option name", button: "Add Option",
                canAdd: { store.canUseLabel($0, forGroup: false, under: nodeID) },
                onAdd: { store.addNode(label: $0, kind: .leaf, under: nodeID) != nil }
            )
        } header: {
            Text("Add Option")
        }
    }

    private func addGroupSection(title: String, placeholder: String, button: String, footer: String) -> some View {
        Section {
            AddField(
                placeholder: placeholder, button: button,
                canAdd: { store.canUseLabel($0, forGroup: true, under: nodeID) },
                onAdd: { addGroup(named: $0) }
            )
            .id(groupFieldGeneration)
        } header: {
            Text(title)
        } footer: {
            Text(footer)
        }
    }

    /// Adds a folder (or, under a "pick one from each" folder, a list); returns
    /// whether it was added. A new list changes what a complete pick is, so if
    /// timers have already been made through this folder it asks first (and
    /// returns `false` for now: the name stays in the field).
    @discardableResult
    private func addGroup(named name: String, confirmed: Bool = false) -> Bool {
        guard store.canUseLabel(name, forGroup: true, under: nodeID) else { return false }
        if isAnd, !timersHere.isEmpty, !confirmed {
            pendingListName = name
            isConfirmingNewList = true
            return false
        }
        return store.addNode(label: name, kind: .or, under: nodeID) != nil
    }
}

/// A color well for a color kept in the store. Dragging around the system
/// picker reports a new color many times a second, and each change to the
/// store saves the whole document; so the color being picked is held here and
/// handed over once the picking pauses (or the well goes away).
private struct StoredColorPicker<Label: View>: View {
    /// The color as stored.
    let color: TimerColor
    let onChange: (TimerColor) -> Void
    @ViewBuilder var label: () -> Label

    /// The color being picked, not yet handed over.
    @State private var picked: Color?

    var body: some View {
        ColorPicker(
            selection: Binding(get: { picked ?? Color(color) }, set: { picked = $0 }),
            supportsOpacity: false,
            label: label
        )
        .task(id: picked) {
            guard picked != nil else { return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            handOver()
        }
        .onDisappear(perform: handOver)
    }

    private func handOver() {
        guard let value = picked else { return }
        picked = nil
        onChange(TimerColor(value))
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
            StoredColorPicker(color: color, onChange: onRecolor) { Text("Color") }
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

/// The name of a folder row in the Edit list (the row also carries the folder's
/// color, and tapping it opens the folder's own page).
private struct FolderEditLabel: View {
    let name: String
    /// A short note under the name ("pick one from each"), if any.
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
            if let detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("edit-folder-\(name)")
    }
}

/// A field and its button for adding something by name. The text being typed
/// lives here and nowhere else: a keystroke redraws this row, not the page
/// around it (which, with every row checking its name against all the others,
/// made typing lag behind the keyboard).
private struct AddField: View {
    let placeholder: String
    let button: String
    /// What the field starts with, and goes back to after an add.
    var seed = ""
    let canAdd: (String) -> Bool
    /// Adds; returns whether it did, in which case the field starts over.
    let onAdd: (String) -> Bool
    /// Why the text can't be added, when that is worth saying.
    var problem: (String) -> String? = { _ in nil }

    @State private var text: String

    init(
        placeholder: String, button: String, seed: String = "",
        canAdd: @escaping (String) -> Bool,
        onAdd: @escaping (String) -> Bool,
        problem: @escaping (String) -> String? = { _ in nil }
    ) {
        self.placeholder = placeholder
        self.button = button
        self.seed = seed
        self.canAdd = canAdd
        self.onAdd = onAdd
        self.problem = problem
        _text = State(initialValue: seed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                TextField(placeholder, text: $text)
                    .autocorrectionDisabled()
                    .onSubmit(add)
                Button(button, action: add)
                    .disabled(!canAdd(text))
            }
            if let problem = problem(text) {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private func add() {
        // Also guards Return in the field, which bypasses the disabled button.
        guard canAdd(text) else { return }
        if onAdd(text) { text = seed }
    }
}

/// The name field of the folder a page is about (also used for an option's
/// name). The text being typed is local to the field: nothing is renamed, or
/// saved, until the edit is finished — Return, leaving the field, or the row
/// going away. A name the store won't take (blank, containing "/", or a
/// sibling's) is said so while typing and dropped when the edit finishes.
private struct NodeNameField: View {
    let label: String
    /// Renames; returns whether the name was taken.
    let onRename: (String) -> Bool
    let isUsable: (String) -> Bool

    @State private var text: String
    @FocusState private var isFocused: Bool

    init(label: String, onRename: @escaping (String) -> Bool, isUsable: @escaping (String) -> Bool) {
        self.label = label
        self.onRename = onRename
        self.isUsable = isUsable
        _text = State(initialValue: label)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField("Name", text: $text)
                .autocorrectionDisabled()
                .focused($isFocused)
                .onSubmit(commit)
            if !isUsable(text) {
                Text(text.contains("/") ? "A name here can't contain “/”." : "That name can't be used here.")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .onChange(of: isFocused) { _, focused in
            if !focused { commit() }
        }
        .onDisappear(perform: commit)
        // Renamed from elsewhere (the Home screen's long press).
        .onChange(of: label) { _, newLabel in
            if !isFocused { text = newLabel }
        }
    }

    private func commit() {
        guard text != label else { return }
        if !isUsable(text) || !onRename(text) { text = label }
    }
}

/// One option of a "pick one from each" folder: its inherited color and an
/// editable name.
private struct OptionEditRow: View {
    let node: TimerNode
    let color: TimerColor
    let onRename: (String) -> Bool
    let isUsable: (String) -> Bool

    var body: some View {
        HStack(spacing: 12) {
            GroupColorControl(color: color, onRecolor: nil)
            NodeNameField(label: node.label, onRename: onRename, isUsable: isUsable)
        }
        .accessibilityIdentifier("edit-option-\(node.label)")
    }
}

/// One timer row: a color element plus the name field, which holds the timer's
/// full path. The name being typed is local to the row: the timer is renamed
/// (and so moved between folders, and saved) only when the edit is finished —
/// Return, leaving the field, or the row going away — never on the way there,
/// so backspacing through `Work/Email` doesn't make a `Work` timer in passing.
/// While the typed name can't be used the row says why, and finishing the edit
/// then puts the timer's actual name back; so does a blank name. The color is editable only for a root timer
/// (a top-level group); a foldered timer inherits its folder's color, shown as a
/// read-only swatch.
private struct TimerEditRow: View {
    let timer: TimerDefinition
    let color: TimerColor
    /// Renames; returns whether the timer now has that name.
    let onRename: (String) -> Bool
    /// Why a name can't be used (it belongs to another timer, or it leads into
    /// a "pick one from each" folder), or nil if it can.
    let problem: (String) -> String?
    var onRecolor: ((TimerColor) -> Void)?

    @State private var name: String
    @FocusState private var isFocused: Bool

    init(
        timer: TimerDefinition,
        color: TimerColor,
        onRename: @escaping (String) -> Bool,
        problem: @escaping (String) -> String?,
        onRecolor: ((TimerColor) -> Void)?
    ) {
        self.timer = timer
        self.color = color
        self.onRename = onRename
        self.problem = problem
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
                    .onSubmit(commit)
                if let problem = currentProblem {
                    Text(problem)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .onChange(of: isFocused) { _, focused in
            if !focused { commit() }
        }
        .onDisappear(perform: commit)
        // Renamed from elsewhere (its folder was renamed).
        .onChange(of: timer.name) { _, newName in
            if !isFocused { name = newName }
        }
        .accessibilityIdentifier("edit-timer-\(timer.displayName)")
    }

    /// Why the typed name can't be used. The name the timer already has is
    /// fine by definition, so nothing is checked until it has been changed:
    /// the check compares against every other timer, and every row is redrawn
    /// whenever anything on the page changes.
    private var currentProblem: String? {
        TimerPath(name).rawValue == timer.name ? nil : problem(name)
    }

    /// Finishes the edit: renames the timer, or, if the name can't be used,
    /// goes back to showing the name it has.
    private func commit() {
        guard TimerPath(name).rawValue != timer.name else {
            name = timer.name
            return
        }
        if problem(name) != nil || !onRename(name) { name = timer.name }
    }
}

#Preview {
    EditTimersView()
        .environmentObject(TimecardStore.previewStore(running: false))
}
