import Foundation

// MARK: - Nodes

/// One node of the and-or tree the timers are stored in.
///
/// - A **leaf** is something you can pick. Outside any "and" node a leaf *is* a
///   timer, and its `id` is the timer's id.
/// - An **or** node is a list to pick one child from, leftmost first. Today's
///   folders are "or" nodes.
/// - An **and** node needs a pick from *each* of its children, in order,
///   leftmost first: a class *and* an activity. Its children are usually "or"
///   lists; a leaf under an "and" is one of the options, not a timer by itself.
///   Each complete set of picks is a timer (see ``TimerCombination``).
///
/// The top of the tree is an implicit "or" over ``TimerTree/roots``.
public struct TimerNode: Identifiable, Codable, Equatable {
    public enum Kind: String, Codable {
        case leaf, or, and
    }

    /// Stable identity; never changes when the node is renamed, moved or
    /// reordered.
    public let id: UUID
    /// The name shown for this node. Not a path.
    public var label: String
    public var kind: Kind
    /// Ordered, leftmost first. Always empty for a leaf.
    public var children: [TimerNode]
    public let createdAt: Date
    /// The per-timer color from before colors moved to top-level groups. Only
    /// read when migrating a file that has no group colors.
    public var color: TimerColor

    public init(
        id: UUID = UUID(),
        label: String,
        kind: Kind,
        children: [TimerNode] = [],
        createdAt: Date = Date(),
        color: TimerColor = .default
    ) {
        self.id = id
        self.label = label
        self.kind = kind
        self.children = kind == .leaf ? [] : children
        self.createdAt = createdAt
        self.color = color
    }

    private enum CodingKeys: String, CodingKey {
        case id, label, kind, children, createdAt, color
    }

    // Tolerant decoding: only id, label and kind are required.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        label = try container.decode(String.self, forKey: .label)
        kind = try container.decode(Kind.self, forKey: .kind)
        let decoded = try container.decodeIfPresent([TimerNode].self, forKey: .children) ?? []
        children = kind == .leaf ? [] : decoded
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date(timeIntervalSinceReferenceDate: 0)
        color = try container.decodeIfPresent(TimerColor.self, forKey: .color) ?? .default
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(label, forKey: .label)
        try container.encode(kind, forKey: .kind)
        if kind != .leaf { try container.encode(children, forKey: .children) }
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(color, forKey: .color)
    }

    /// `true` for an "or" or "and" node.
    public var isGroup: Bool { kind != .leaf }
}

/// A timer made of several picks: one complete way through an "and" node,
/// such as *CSE 312* and *lecture* under *school*.
///
/// It is created the first time that set of picks is made and keeps its `id`
/// from then on, so its runs stay together even if the labels or the order of
/// the choices change later. Its name is derived from the tree
/// (`school/CSE 312/lecture`), not stored.
public struct TimerCombination: Identifiable, Codable, Equatable {
    /// The timer's id: what runs refer to.
    public let id: UUID
    /// The leaves picked. Which choice each belongs to follows from the tree.
    public var leaves: [UUID]
    public let createdAt: Date

    public init(id: UUID = UUID(), leaves: [UUID], createdAt: Date = Date()) {
        self.id = id
        self.leaves = leaves
        self.createdAt = createdAt
    }
}

// MARK: - Walking the tree

/// Where a series of picks has got to.
public enum TreeWalk: Equatable {
    /// More to pick: show `options` (the children of an "or" node, leftmost
    /// first). `parent` is that node, or `nil` at the top of the tree.
    /// `insideAnd` is true once the picks have passed through an "and" node:
    /// a leaf offered then is an option, not a timer.
    case choosing(options: [TimerNode], parent: TimerNode?, insideAnd: Bool)
    /// Every choice is made. `leaves` are the leaves picked, in the order they
    /// were picked. `andEntryPick` is the index of the pick that entered the
    /// outermost "and" node, or `nil` if there was none (the walk was a plain
    /// timer tap).
    case complete(leaves: [UUID], andEntryPick: Int?)
}

// MARK: - The tree

/// The and-or tree of timers. See ``TimerNode``.
///
/// Encoded as a plain array of the root nodes.
public struct TimerTree: Codable, Equatable {
    /// The children of the implicit "or" at the top, leftmost first.
    public var roots: [TimerNode]

    public init(roots: [TimerNode] = []) {
        self.roots = roots
    }

    public init(from decoder: Decoder) throws {
        roots = try decoder.singleValueContainer().decode([TimerNode].self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(roots)
    }

    public var isEmpty: Bool { roots.isEmpty }

    /// Whether any node still carries a color of its own (see ``clearColors()``).
    public var hasNodeColors: Bool {
        func any(_ nodes: [TimerNode]) -> Bool {
            nodes.contains { $0.color != .default || any($0.children) }
        }
        return any(roots)
    }

    /// Resets every node's own color. Those are left over from before colors
    /// belonged to top-level groups (``TimecardData/topLevelColors``); once the
    /// groups have their colors nothing reads them, and they are not written
    /// to the file.
    public mutating func clearColors() {
        func cleared(_ nodes: [TimerNode]) -> [TimerNode] {
            nodes.map { node in
                var node = node
                node.color = .default
                node.children = cleared(node.children)
                return node
            }
        }
        roots = cleared(roots)
    }

    // MARK: Building from a path list

    /// The tree equivalent to a list of path-named timers
    /// (`Work/Meetings/Standup`), as stored before the tree existed: every
    /// folder becomes an "or" node placed where its first timer was, and every
    /// timer a leaf that keeps its id.
    public init(timers: [TimerDefinition]) {
        roots = []
        for timer in timers {
            let labels = timer.path.components
            guard !labels.isEmpty else { continue }
            insertLeaf(
                TimerNode(id: timer.id, label: labels[labels.count - 1], kind: .leaf,
                          createdAt: timer.createdAt, color: timer.color),
                inGroupAt: Array(labels.dropLast()),
                groupDate: timer.createdAt
            )
        }
    }

    // MARK: Lookup

    /// The node with `id`, wherever it is.
    public func node(_ id: UUID) -> TimerNode? {
        lineage(of: id)?.last
    }

    /// The nodes from a root down to (and including) the node with `id`.
    public func lineage(of id: UUID) -> [TimerNode]? {
        func search(_ nodes: [TimerNode], _ trail: [TimerNode]) -> [TimerNode]? {
            for node in nodes {
                let here = trail + [node]
                if node.id == id { return here }
                if let found = search(node.children, here) { return found }
            }
            return nil
        }
        return search(roots, [])
    }

    /// The children of the node with `parentID` (the roots for `nil`). Empty for
    /// an unknown id or a leaf.
    public func children(of parentID: UUID?) -> [TimerNode] {
        guard let parentID else { return roots }
        return node(parentID)?.children ?? []
    }

    /// The group reached by following `labels` from the top through groups
    /// (`["Work", "Meetings"]`), or `nil`. An empty list has no node: it is the
    /// top of the tree.
    public func group(atLabels labels: [String]) -> TimerNode? {
        var level = roots
        var found: TimerNode?
        for label in labels {
            guard let next = level.first(where: { $0.isGroup && $0.label == label }) else { return nil }
            found = next
            level = next.children
        }
        return found
    }

    /// Every leaf id in the tree.
    public var leafIDs: Set<UUID> {
        var ids = Set<UUID>()
        func collect(_ nodes: [TimerNode]) {
            for node in nodes {
                if node.kind == .leaf { ids.insert(node.id) } else { collect(node.children) }
            }
        }
        collect(roots)
        return ids
    }

    // MARK: Timers

    /// The timers the tree defines, in display order (depth first, leftmost
    /// first): every leaf outside an "and" node, named by the labels on the way
    /// down to it, and, at each outermost "and" node, the `combinations` made
    /// through it that the tree can still name.
    public func timers(combinations: [TimerCombination] = []) -> [TimerDefinition] {
        var result: [TimerDefinition] = []
        func visit(_ nodes: [TimerNode], prefix: [String]) {
            for node in nodes {
                switch node.kind {
                case .leaf:
                    result.append(TimerDefinition(
                        id: node.id,
                        name: (prefix + [node.label]).joined(separator: TimerPath.separator),
                        color: node.color,
                        createdAt: node.createdAt
                    ))
                case .or:
                    visit(node.children, prefix: prefix + [node.label])
                case .and:
                    for combination in combinations {
                        guard let labels = Self.labels(picking: Set(combination.leaves), in: node, isChoice: false)
                        else { continue }
                        result.append(TimerDefinition(
                            id: combination.id,
                            name: (prefix + labels).joined(separator: TimerPath.separator),
                            createdAt: combination.createdAt
                        ))
                    }
                }
            }
        }
        visit(roots, prefix: [])
        return result
    }

    /// The labels along the way through `node` when exactly the leaves in
    /// `picked` are chosen, or `nil` if they don't make one complete way through
    /// it. A group that is itself one of an "and" node's choices (`isChoice`)
    /// doesn't contribute its label: `school/CSE 312/lecture`, not
    /// `school/class/CSE 312/activity/lecture`.
    private static func labels(picking picked: Set<UUID>, in node: TimerNode, isChoice: Bool) -> [String]? {
        guard let (labels, used) = resolve(picked, in: node, isChoice: isChoice), used == picked.count else {
            return nil
        }
        return labels
    }

    private static func resolve(_ picked: Set<UUID>, in node: TimerNode, isChoice: Bool) -> (labels: [String], used: Int)? {
        let own = isChoice ? [] : [node.label]
        switch node.kind {
        case .leaf:
            return picked.contains(node.id) ? ([node.label], 1) : nil
        case .or:
            let ways = node.children.compactMap { resolve(picked, in: $0, isChoice: false) }
            guard ways.count == 1 else { return nil }      // exactly one child picked
            return (own + ways[0].labels, ways[0].used)
        case .and:
            guard !node.children.isEmpty else { return nil }
            var labels = own
            var used = 0
            for child in node.children {
                guard let way = resolve(picked, in: child, isChoice: child.isGroup) else { return nil }
                labels += way.labels
                used += way.used
            }
            return (labels, used)
        }
    }

    // MARK: Walking

    /// Follows `picks` (node ids, in the order they were tapped) from the top.
    ///
    /// At an "or" node the next pick chooses one child. An "and" node needs no
    /// pick of its own: its children are taken in order, leftmost first, so
    /// picking an "and" node leads straight to its first choice, and finishing
    /// one choice leads to the next. Picks that don't fit (a node that isn't on
    /// offer) end the walk where it stands.
    public func walk(_ picks: [UUID]) -> TreeWalk {
        follow(picks).walk
    }

    /// How many of `picks`, from the first, ``walk(_:)`` can follow. Fewer than
    /// all of them means the rest no longer fit the tree (a node was removed or
    /// moved since they were made).
    public func followablePickCount(_ picks: [UUID]) -> Int {
        follow(picks).used
    }

    private func follow(_ picks: [UUID]) -> (walk: TreeWalk, used: Int) {
        // Nodes still to be dealt with; the last is next. `nil` is the top.
        var pending: [TimerNode?] = [nil]
        var leaves: [UUID] = []
        var nextPick = 0
        var andEntryPick: Int?
        var insideAnd = false

        while let current = pending.popLast() {
            let options: [TimerNode]
            if let node = current {
                switch node.kind {
                case .leaf:
                    leaves.append(node.id)
                    continue
                case .and:
                    if andEntryPick == nil { andEntryPick = max(0, nextPick - 1) }
                    insideAnd = true
                    pending.append(contentsOf: node.children.reversed().map { Optional($0) })
                    continue
                case .or:
                    options = node.children
                }
            } else {
                options = roots
            }
            guard nextPick < picks.count,
                  let chosen = options.first(where: { $0.id == picks[nextPick] }) else {
                return (.choosing(options: options, parent: current, insideAnd: insideAnd), nextPick)
            }
            nextPick += 1
            pending.append(chosen)
        }
        return (.complete(leaves: leaves, andEntryPick: andEntryPick), nextPick)
    }

    // MARK: Changing the tree

    /// Adds `leaf` at the end of the group reached by `labels`, creating "or"
    /// groups for any that don't exist yet (dated `groupDate`).
    public mutating func insertLeaf(_ leaf: TimerNode, inGroupAt labels: [String], groupDate: Date = Date()) {
        func insert(into nodes: inout [TimerNode], _ remaining: ArraySlice<String>) {
            guard let label = remaining.first else {
                nodes.append(leaf)
                return
            }
            if let index = nodes.firstIndex(where: { $0.isGroup && $0.label == label }) {
                insert(into: &nodes[index].children, remaining.dropFirst())
            } else {
                var group = TimerNode(label: label, kind: .or, createdAt: groupDate)
                insert(into: &group.children, remaining.dropFirst())
                nodes.append(group)
            }
        }
        insert(into: &roots, labels[...])
    }

    /// The id of the group reached by `labels` (`nil` for the top), creating
    /// "or" groups for any that don't exist yet. A group created directly under
    /// `hint.parentID` is placed at `hint.index` instead of at the end, so a
    /// folder re-created where one was just taken out keeps its place.
    public mutating func ensureGroups(
        _ labels: [String],
        date: Date = Date(),
        hint: (parentID: UUID?, index: Int)? = nil
    ) -> UUID? {
        var parentID: UUID?
        for label in labels {
            if let existing = children(of: parentID).first(where: { $0.isGroup && $0.label == label }) {
                parentID = existing.id
                continue
            }
            let group = TimerNode(label: label, kind: .or, createdAt: date)
            let here = parentID
            updateChildren(of: here) { children in
                if let hint, hint.parentID == here {
                    children.insert(group, at: min(max(0, hint.index), children.count))
                } else {
                    children.append(group)
                }
            }
            parentID = group.id
        }
        return parentID
    }

    /// Applies `change` to the node with `id`. Returns whether it was found.
    @discardableResult
    public mutating func update(_ id: UUID, _ change: (inout TimerNode) -> Void) -> Bool {
        func apply(_ nodes: inout [TimerNode]) -> Bool {
            for index in nodes.indices {
                if nodes[index].id == id {
                    change(&nodes[index])
                    if nodes[index].kind == .leaf { nodes[index].children = [] }
                    return true
                }
                if apply(&nodes[index].children) { return true }
            }
            return false
        }
        return apply(&roots)
    }

    /// Applies `change` to the child list of the node with `parentID` (the roots
    /// for `nil`). Returns whether the parent was found; a leaf has no list.
    @discardableResult
    public mutating func updateChildren(of parentID: UUID?, _ change: (inout [TimerNode]) -> Void) -> Bool {
        guard let parentID else {
            change(&roots)
            return true
        }
        guard node(parentID)?.isGroup == true else { return false }
        return update(parentID) { change(&$0.children) }
    }

    /// Takes the node with `id` (and everything under it) out of the tree and
    /// returns it with the index it had among its siblings.
    @discardableResult
    public mutating func remove(_ id: UUID) -> (node: TimerNode, parentID: UUID?, index: Int)? {
        func take(from nodes: inout [TimerNode], parentID: UUID?) -> (TimerNode, UUID?, Int)? {
            if let index = nodes.firstIndex(where: { $0.id == id }) {
                return (nodes.remove(at: index), parentID, index)
            }
            for index in nodes.indices {
                if let found = take(from: &nodes[index].children, parentID: nodes[index].id) { return found }
            }
            return nil
        }
        return take(from: &roots, parentID: nil).map { (node: $0.0, parentID: $0.1, index: $0.2) }
    }

    /// Removes each of `ids` that is a group with nothing left in it, deepest
    /// first. Used after taking a node out, so that a folder disappears with its
    /// last timer (as it always has) without touching groups elsewhere that
    /// were created empty on purpose.
    public mutating func pruneEmptyGroups(among ids: [UUID]) {
        for id in ids.reversed() {
            if let node = node(id), node.isGroup, node.children.isEmpty {
                remove(id)
            }
        }
    }

    /// Reorders the children of the node with `parentID` (the roots for `nil`),
    /// with the semantics of SwiftUI's `onMove(fromOffsets:toOffset:)`.
    public mutating func moveChildren(of parentID: UUID?, fromOffsets source: IndexSet, toOffset destination: Int) {
        updateChildren(of: parentID) { children in
            let valid = source.filter { children.indices.contains($0) }
            guard !valid.isEmpty else { return }
            let moving = valid.map { children[$0] }
            for index in valid.sorted(by: >) { children.remove(at: index) }
            let adjusted = destination - valid.filter { $0 < destination }.count
            children.insert(contentsOf: moving, at: min(max(0, adjusted), children.count))
        }
    }

    /// Moves `incoming`'s children into `target`, joining groups that share a
    /// label all the way down (what merging two folders means for paths).
    public static func merge(_ incoming: [TimerNode], into target: inout [TimerNode]) {
        for node in incoming {
            if node.isGroup, let index = target.firstIndex(where: { $0.isGroup && $0.label == node.label }) {
                merge(node.children, into: &target[index].children)
            } else {
                target.append(node)
            }
        }
    }

    /// Gives every node a label no sibling of the same sort (leaf or group)
    /// already has, by adding " (2)", " (3)", … to the later ones. Returns
    /// whether anything changed.
    ///
    /// Editing never produces such duplicates, but a file can hold them (two
    /// timers saved on one path by an old build, a merged or hand-edited
    /// backup). Two timers with one name can't be told apart on screen or in
    /// the CSV; renaming keeps both, with their ids and history.
    @discardableResult
    public mutating func makeSiblingLabelsUnique() -> Bool {
        func fix(_ nodes: inout [TimerNode]) -> Bool {
            var changed = false
            var taken: [Bool: Set<String>] = [true: [], false: []]
            for index in nodes.indices {
                let isGroup = nodes[index].isGroup
                let label = nodes[index].label
                if taken[isGroup]!.contains(label) {
                    var number = 2
                    while taken[isGroup]!.contains("\(label) (\(number))")
                            || nodes.contains(where: { $0.isGroup == isGroup && $0.label == "\(label) (\(number))" }) {
                        number += 1
                    }
                    nodes[index].label = "\(label) (\(number))"
                    changed = true
                }
                taken[isGroup]!.insert(nodes[index].label)
                if fix(&nodes[index].children) { changed = true }
            }
            return changed
        }
        return fix(&roots)
    }

    // MARK: Turning a folder of folders into an "and" node

    /// Whether ``convertToAnd(_:firstChoiceLabel:secondChoiceLabel:)`` can turn
    /// the node with `id` into an "and" node while keeping its timers: it must be
    /// an "or" node outside any "and", with at least one child, whose children
    /// are all "or" nodes holding only leaves (`school/lecture/CSE 312`,
    /// `school/homework/CSE 312`, …).
    public func canConvertToAnd(_ id: UUID) -> Bool {
        guard let lineage = lineage(of: id), let node = lineage.last, node.kind == .or,
              !lineage.dropLast().contains(where: { $0.kind == .and }),
              !node.children.isEmpty else { return false }
        return node.children.allSatisfy { child in
            child.kind == .or && !child.children.isEmpty && child.children.allSatisfy { $0.kind == .leaf }
        }
    }

    /// Turns a folder of folders into an "and" node with two choices: first one
    /// of its former subfolders, then one of the timer names found in them.
    /// Every existing timer becomes the matching combination and keeps its id
    /// and its name, so its history carries on. Returns those combinations, or
    /// `nil` if the node doesn't have that shape (see ``canConvertToAnd(_:)``).
    public mutating func convertToAnd(
        _ id: UUID,
        firstChoiceLabel: String,
        secondChoiceLabel: String,
        now: Date = Date()
    ) -> [TimerCombination]? {
        guard canConvertToAnd(id), let node = node(id) else { return nil }
        var first = TimerNode(label: firstChoiceLabel, kind: .or, createdAt: now)
        var second = TimerNode(label: secondChoiceLabel, kind: .or, createdAt: now)
        var combinations: [TimerCombination] = []
        for subfolder in node.children {
            let option = TimerNode(label: subfolder.label, kind: .leaf, createdAt: subfolder.createdAt)
            first.children.append(option)
            for timer in subfolder.children {
                let inner: TimerNode
                if let existing = second.children.first(where: { $0.label == timer.label }) {
                    inner = existing
                } else {
                    inner = TimerNode(label: timer.label, kind: .leaf, createdAt: timer.createdAt)
                    second.children.append(inner)
                }
                combinations.append(TimerCombination(
                    id: timer.id, leaves: [option.id, inner.id], createdAt: timer.createdAt
                ))
            }
        }
        update(id) {
            $0.kind = .and
            $0.children = [first, second]
        }
        return combinations
    }
}
