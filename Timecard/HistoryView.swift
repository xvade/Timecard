import SwiftUI
import UIKit
import TimecardKit

/// The history screen (page 2, to the right of Home).
///
/// A vertical, Calendar-style timeline: every day is a full-day grid (the
/// hours after "now" are just empty grid) with timer runs drawn as colored
/// blocks in a single column — they never overlap because only one timer runs at
/// a time. A header bar at the top always shows the day currently at the top of
/// the viewport; day boundaries are marked inline. It opens scrolled to "now,"
/// scrolling up loads older days, and **pinch zooms the hour density centered on
/// the point under your fingers**.
///
/// The scrolling/zoom is backed by a `UIScrollView` (``TimelineScrollView``) so
/// the content offset can be driven directly each frame: as the density changes,
/// the timeline genuinely re-lays out and the focal point is held fixed, with no
/// per-frame `scrollTo` lag or bounds-clamping jitter.
struct HistoryView: View {
    @EnvironmentObject private var store: TimecardStore
    @Environment(\.scenePhase) private var scenePhase

    /// Points per hour on the time axis; adjustable via pinch-to-zoom. The high
    /// maximum (≈ a 1-minute run rendered ~40pt tall) lets very short runs be
    /// tapped and edited comfortably; the windowed, surface-free rendering keeps
    /// it cheap even at this density.
    @State private var hourHeight: CGFloat = 56
    private let minHourHeight: CGFloat = 16
    private let maxHourHeight: CGFloat = 2400
    private let gutterWidth: CGFloat = 58

    private let calendar = Calendar.current

    /// Current time; refreshed on appear / foreground, when tapping "Now", and
    /// every ``clockInterval`` while the page is up, so the running block and
    /// the "now" line keep moving and a new day appears at midnight.
    @State private var now = Date()
    /// How often `now` is refreshed. At the closest zoom a minute is 40 points,
    /// so this keeps the "now" line within a few points of the truth.
    private static let clockInterval: TimeInterval = 15
    /// One timer for the life of the app, not one per value of this view.
    private static let clock = Timer.publish(every: clockInterval, tolerance: 2, on: .main, in: .common).autoconnect()
    /// Oldest day loaded (local midnight); extended as the user scrolls up.
    @State private var earliestDay = Calendar.current.date(
        byAdding: .day, value: -14, to: Calendar.current.startOfDay(for: Date())
    )!
    @State private var loadingMore = false
    /// Index (into `days`) of the day currently at the top of the viewport,
    /// reported by the scroll view to drive the header bar.
    @State private var topDayIndex = 0
    /// Bumping this asks the scroll view to animate back to "now".
    @State private var scrollToNowToken = 0
    /// The run currently being edited on the timeline (tap a block to enter edit
    /// mode), or `nil` when not editing. Holds a completed entry's id or — since
    /// the running timer is editable too — the live ``ActiveRun``'s id.
    @State private var editingEntryID: UUID?
    /// The entry whose details popup (delete / change timer) is open, if any.
    /// Set by tapping a block a second time while in edit mode.
    @State private var detailsEntry: EntryRef?
    /// True only while a start/end handle is actively being dragged. Scrolling is
    /// allowed throughout edit mode and suspended just for the duration of a
    /// handle drag, so the drag adjusts the run instead of panning the timeline.
    @State private var isDraggingHandle = false

    private var today: Date { calendar.startOfDay(for: now) }

    /// Loaded days, oldest first (top) through today (bottom).
    private var days: [Date] {
        var result: [Date] = []
        var day = earliestDay
        while day <= today {
            result.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result
    }

    private var currentTopDay: Date {
        days.indices.contains(topDayIndex) ? days[topDayIndex] : (days.last ?? today)
    }

    private var isEmptyHistory: Bool {
        store.entries.isEmpty && store.activeRun == nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HistoryHeaderBar(day: currentTopDay, isToday: calendar.isDate(currentTopDay, inSameDayAs: today)) {
                now = Date()
                scrollToNowToken += 1
            }

            TimelineScrollView(
                geometry: TimelineGeometry(days: days, calendar: calendar),
                hourHeight: $hourHeight,
                minHourHeight: minHourHeight,
                maxHourHeight: maxHourHeight,
                gutterWidth: gutterWidth,
                now: now,
                calendar: calendar,
                store: store,
                topDayIndex: $topDayIndex,
                onNeedOlderDays: loadOlderDays,
                scrollToNowToken: scrollToNowToken,
                editingEntryID: editingEntryID,
                isDraggingHandle: isDraggingHandle,
                onSelectEntry: { editingEntryID = $0 },
                onDismissEdit: { editingEntryID = nil },
                onCommitEdit: { id, start, stop in
                    // The live run and completed entries share the edit pipeline;
                    // route by which one this id belongs to (only the run's start
                    // moves — its end is always "now").
                    if store.activeRun?.id == id {
                        store.updateActiveRunStart(start, now: now)
                    } else {
                        store.updateEntry(id, startedAt: start, stoppedAt: stop)
                    }
                },
                onHandleDragChanged: { isDraggingHandle = $0 },
                onEditDetails: { detailsEntry = EntryRef(id: $0) },
                onTapEmpty: { time in
                    // Below the "now" line: edit the running run, which ends at
                    // the line and may be too thin to tap. Elsewhere: fill a
                    // bounded blank gap with a new run and edit that. A tap in
                    // the open-ended past, or below the line with nothing
                    // running, does nothing (the store returns nil).
                    if let id = store.runningRunID(forTapAt: time, now: now)
                        ?? store.createGapFillEntry(at: time, now: now) {
                        editingEntryID = id
                    }
                }
            )
        }
        .overlay {
            if isEmptyHistory {
                ContentUnavailableView(
                    "No history yet",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("Start a timer and your runs will appear here.")
                )
            }
        }
        .sheet(item: $detailsEntry) { ref in
            BlockDetailsSheet(entryID: ref.id, onDeleted: { editingEntryID = nil })
                .environmentObject(store)
        }
        .onAppear { now = Date() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { now = Date() }
        }
        .onReceive(Self.clock) { time in
            // Not under a finger that is dragging a run's handle (the handle's
            // limit is "now"), and not while the app isn't in front.
            if scenePhase == .active, !isDraggingHandle { now = time }
        }
    }

    /// Prepends an older chunk of days (the scroll view compensates its offset so
    /// the view doesn't jump). Guarded so overlapping scroll events don't stack.
    private func loadOlderDays() {
        guard !loadingMore else { return }
        loadingMore = true
        if let older = calendar.date(byAdding: .day, value: -30, to: earliestDay) {
            earliestDay = older
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { loadingMore = false }
    }
}

// MARK: - Header bar

/// Always-visible bar showing the day currently at the top of the timeline,
/// plus the "Now" jump-to-present button.
private struct HistoryHeaderBar: View {
    let day: Date
    let isToday: Bool
    let onNow: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(Self.relative(day, isToday: isToday))
                .font(.title3.weight(.semibold))
            Text(Self.dateFormatter.string(from: day))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Now", action: onNow)
                .font(.subheadline.weight(.semibold))
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color(.separator)).frame(height: 0.5)
        }
    }

    private static func relative(_ day: Date, isToday: Bool) -> String {
        if isToday { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return weekdayFormatter.string(from: day)
    }

    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("EEEE"); return f
    }()
    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("MMMMd"); return f
    }()
}

// MARK: - UIScrollView wrapper

/// Hosts the timeline content in a `UIScrollView` so scroll position can be
/// driven directly. The pinch handler changes the density and re-pins the focal
/// point in the same frame; vertical scrolling and infinite upward loading are
/// handled in the coordinator.
private struct TimelineScrollView: UIViewRepresentable {
    /// Loaded days and where each sits on the (elapsed-time) vertical axis.
    let geometry: TimelineGeometry
    @Binding var hourHeight: CGFloat
    let minHourHeight: CGFloat
    let maxHourHeight: CGFloat
    let gutterWidth: CGFloat
    let now: Date
    let calendar: Calendar
    let store: TimecardStore
    @Binding var topDayIndex: Int
    let onNeedOlderDays: () -> Void
    let scrollToNowToken: Int
    let editingEntryID: UUID?
    let isDraggingHandle: Bool
    let onSelectEntry: (UUID) -> Void
    let onDismissEdit: () -> Void
    let onCommitEdit: (UUID, Date, Date) -> Void
    let onHandleDragChanged: (Bool) -> Void
    let onEditDetails: (UUID) -> Void
    let onTapEmpty: (Date) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.delegate = context.coordinator
        scrollView.alwaysBounceVertical = true
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.backgroundColor = .systemBackground

        let host = context.coordinator.host
        host.view.backgroundColor = .clear
        scrollView.addSubview(host.view)

        let pinch = UIPinchGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePinch(_:))
        )
        pinch.delegate = context.coordinator
        scrollView.addGestureRecognizer(pinch)

        context.coordinator.scrollView = scrollView
        return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.apply()
    }

    // MARK: Coordinator

    final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        var parent: TimelineScrollView
        weak var scrollView: UIScrollView?
        let host = UIHostingController(rootView: AnyView(Color.clear))

        /// Density actually rendered right now (drives all geometry). Mirrors the
        /// SwiftUI binding except during a pinch, when this leads and the binding
        /// is updated on release.
        private var currentHourHeight: CGFloat = 56
        /// The top of the timeline as of the last layout, to tell days added
        /// above it (older days loaded) from days added below (midnight).
        private var lastOrigin: Date?
        private var didInitialScroll = false
        private var lastScrollToNowToken = Int.min
        private var lastReportedTopDay = -1

        // Pinch state, captured at gesture start.
        private var isPinching = false
        private var pinchBaseHeight: CGFloat = 56
        private var pinchK: CGFloat = 0           // focal content-Y per point of hourHeight
        private var pinchFocalScreenY: CGFloat = 0

        init(_ parent: TimelineScrollView) {
            self.parent = parent
            self.currentHourHeight = parent.hourHeight
            host.view.translatesAutoresizingMaskIntoConstraints = true
            super.init()
        }

        private var geometry: TimelineGeometry { parent.geometry }
        private var contentHeight: CGFloat {
            CGFloat(geometry.totalHours) * currentHourHeight + TimelineContent.roomBelowToday
        }

        /// Index of the day at content-coordinate `y`.
        private func dayIndex(atY y: CGFloat) -> Int {
            geometry.dayIndex(atHours: Double(y / currentHourHeight))
        }
        /// Range of day indices currently rendered (see windowing in `relayout`).
        private var lastRenderedRange: Range<Int> = 0..<0

        // MARK: Layout

        /// The days whose rows are worth building right now: those overlapping the
        /// viewport, plus a one-day buffer above and below. Only these are
        /// rendered (the rest is empty space inside a full-height container), so
        /// the SwiftUI tree stays small — fast to rebuild each pinch frame and
        /// free of giant offscreen drawing surfaces.
        private func visibleRange() -> Range<Int> {
            guard let scrollView, currentHourHeight > 0, !geometry.days.isEmpty else { return 0..<0 }
            let first = max(0, dayIndex(atY: scrollView.contentOffset.y) - 1)
            let last = min(geometry.days.count,
                           dayIndex(atY: scrollView.contentOffset.y + scrollView.bounds.height) + 2)
            return first..<max(first, last)
        }

        /// Pushes the current days/density into the hosting view and resizes the
        /// scroll content. Never touches the scroll offset.
        private func relayout(width: CGFloat) {
            let range = visibleRange()
            lastRenderedRange = range
            host.rootView = AnyView(
                TimelineContent(
                    geometry: geometry,
                    visibleRange: range,
                    hourHeight: currentHourHeight,
                    gutterWidth: parent.gutterWidth,
                    width: width,
                    now: parent.now,
                    calendar: parent.calendar,
                    store: parent.store,
                    editingEntryID: parent.editingEntryID,
                    onSelectEntry: parent.onSelectEntry,
                    onDismissEdit: parent.onDismissEdit,
                    onCommitEdit: parent.onCommitEdit,
                    onHandleDragChanged: parent.onHandleDragChanged,
                    onEditDetails: parent.onEditDetails,
                    onTapEmpty: parent.onTapEmpty
                )
            )
            let size = CGSize(width: width, height: contentHeight)
            host.view.frame = CGRect(origin: .zero, size: size)
            scrollView?.contentSize = size
            host.view.layoutIfNeeded()
        }

        /// Called from `updateUIView` for any SwiftUI-side change.
        func apply() {
            guard let scrollView, scrollView.bounds.width > 0 else { return }
            if !isPinching { currentHourHeight = parent.hourHeight }
            // Scrolling stays available in edit mode; it's suspended only while a
            // start/end handle is actively being dragged, so the drag resizes the
            // run instead of panning the timeline underneath it.
            scrollView.isScrollEnabled = !parent.isDraggingHandle
            relayout(width: scrollView.bounds.width)

            // Keep the viewport steady when older days are prepended at the top.
            // (A day added at the bottom, at midnight, moves nothing.)
            let addedAbove = geometry.hoursAddedAbove(lastOrigin)
            if addedAbove > 0 {
                scrollView.contentOffset.y += CGFloat(addedAbove) * currentHourHeight
            }
            lastOrigin = geometry.origin

            if !didInitialScroll {
                didInitialScroll = true
                DispatchQueue.main.async {
                    self.scrollToNow(animated: false)
                    self.reportTopDay()
                }
            } else if parent.scrollToNowToken != lastScrollToNowToken {
                lastScrollToNowToken = parent.scrollToNowToken
                scrollToNow(animated: true)
            }
        }

        // MARK: Scrolling helpers

        private func clampedOffset(_ y: CGFloat) -> CGFloat {
            guard let scrollView else { return max(0, y) }
            let maxY = max(0, scrollView.contentSize.height - scrollView.bounds.height)
            return min(maxY, max(0, y))
        }

        /// Positions "now" near the bottom of the viewport.
        private func scrollToNow(animated: Bool) {
            guard let scrollView, !geometry.days.isEmpty else { return }
            let nowContentY = CGFloat(geometry.hours(at: parent.now)) * currentHourHeight
            let target = clampedOffset(nowContentY - scrollView.bounds.height * 0.85)
            scrollView.setContentOffset(CGPoint(x: 0, y: target), animated: animated)
        }

        /// Reports which day sits at the top of the viewport, for the header bar.
        private func reportTopDay() {
            guard let scrollView, currentHourHeight > 0, !geometry.days.isEmpty else { return }
            let idx = dayIndex(atY: scrollView.contentOffset.y + 1)
            guard idx != lastReportedTopDay else { return }
            lastReportedTopDay = idx
            DispatchQueue.main.async { self.parent.topDayIndex = idx }
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard !isPinching else { return }
            reportTopDay()
            // Re-window only when scrolling brings new days into range (positions
            // are absolute, so days already rendered stay correct meanwhile).
            if visibleRange() != lastRenderedRange {
                relayout(width: scrollView.bounds.width)
            }
            // Near the top edge, ask for older days.
            if scrollView.contentOffset.y < scrollView.bounds.height * 0.5 {
                parent.onNeedOlderDays()
            }
        }

        // MARK: Pinch-to-zoom

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard let scrollView, parent.editingEntryID == nil else { return }
            switch gesture.state {
            case .began:
                isPinching = true
                scrollView.isScrollEnabled = false
                pinchBaseHeight = currentHourHeight
                // location(in: scrollView) is in content coordinates.
                let focalContentY = gesture.location(in: scrollView).y
                pinchK = focalContentY / max(1, pinchBaseHeight)
                pinchFocalScreenY = focalContentY - scrollView.contentOffset.y

            case .changed:
                let newHeight = min(parent.maxHourHeight,
                                    max(parent.minHourHeight, pinchBaseHeight * gesture.scale))
                currentHourHeight = newHeight
                relayout(width: scrollView.bounds.width)
                // Hold the focal time at the same on-screen position.
                let target = clampedOffset(pinchK * newHeight - pinchFocalScreenY)
                scrollView.contentOffset = CGPoint(x: 0, y: target)
                reportTopDay()

            case .ended, .cancelled, .failed:
                isPinching = false
                scrollView.isScrollEnabled = true
                let finalHeight = currentHourHeight
                DispatchQueue.main.async { self.parent.hourHeight = finalHeight }

            default:
                break
            }
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}

// MARK: - Timeline content (the scroll view's content)

/// The scroll view's content: a full-height container in which only the days in
/// `visibleRange` are actually rendered, each placed at its absolute position.
/// Everything else is empty space, so the tree stays small regardless of how
/// many days are loaded.
private struct TimelineContent: View {
    let geometry: TimelineGeometry
    let visibleRange: Range<Int>
    let hourHeight: CGFloat
    let gutterWidth: CGFloat
    let width: CGFloat
    let now: Date
    let calendar: Calendar
    let store: TimecardStore
    let editingEntryID: UUID?
    let onSelectEntry: (UUID) -> Void
    let onDismissEdit: () -> Void
    let onCommitEdit: (UUID, Date, Date) -> Void
    let onHandleDragChanged: (Bool) -> Void
    let onEditDetails: (UUID) -> Void
    let onTapEmpty: (Date) -> Void

    /// Blank space kept below the end of today, in points at any zoom. The area
    /// under the "now" line is where the running run is tapped to edit it; late
    /// in the day (or zoomed out) the rest of today is too short for that, and
    /// without this "now" would sit at the very bottom of the screen.
    static let roomBelowToday: CGFloat = 120

    private var days: [Date] { geometry.days }
    /// Where the last loaded day ends.
    private var daysHeight: CGFloat { CGFloat(geometry.totalHours) * hourHeight }
    private var totalHeight: CGFloat { daysHeight + Self.roomBelowToday }
    private var earliestDay: Date { geometry.origin ?? now }
    private var editingEntry: TimeEntry? {
        editingEntryID.flatMap { id in store.entries.first { $0.id == id } }
    }
    /// The live run, when *it* is the thing being edited (its id is selected).
    private var editingActiveRun: ActiveRun? {
        guard let id = editingEntryID, let run = store.activeRun, run.id == id else { return nil }
        return run
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.frame(width: width, height: totalHeight)
            // Day grid (hour rows, the day-boundary line, the "now" line). Only
            // the windowed days are built, so the tree stays small at any zoom.
            ForEach(visibleRange, id: \.self) { index in
                let day = days[index]
                let dayHeight = CGFloat(geometry.lengthInHours(ofDay: index)) * hourHeight
                DayColumn(
                    day: day,
                    isToday: calendar.isDate(day, inSameDayAs: now),
                    hourHeight: hourHeight,
                    height: dayHeight,
                    gutterWidth: gutterWidth,
                    width: width,
                    now: now,
                    calendar: calendar,
                    onTapEmpty: onTapEmpty
                )
                .frame(width: width, height: dayHeight, alignment: .topLeading)
                .offset(y: CGFloat(geometry.startHours(ofDay: index)) * hourHeight)
            }

            // The room below today: closed off by the line where tomorrow starts,
            // and tappable like the rest of the future.
            ZStack(alignment: .topLeading) {
                Color.clear
                Rectangle().fill(Color(.separator)).frame(width: width, height: 1)
            }
            .frame(width: width, height: Self.roomBelowToday, alignment: .topLeading)
            .contentShape(Rectangle())
            .onTapGesture {
                if let end = geometry.date(atHours: geometry.totalHours) { onTapEmpty(end) }
            }
            .offset(y: daysHeight)

            // Runs as whole blocks on the continuous timeline: a run that crosses
            // midnight is a single block (drawn above the grid), and it re-marks
            // the day-boundary line across itself so the boundary reads through.
            // Windowed by vertical span so off-screen (and very tall multi-day)
            // runs cost nothing.
            ForEach(timelineRuns) { run in
                // A run's selection id: a completed entry's id, or — for the live
                // run — the active run's id, so tapping it enters edit mode too.
                let selectionID = run.entryID ?? (run.isInProgress ? store.activeRun?.id : nil)
                // Skip the run currently being edited; the bright overlay draws it.
                if selectionID == nil || selectionID != editingEntryID {
                    let top = y(for: run.start)
                    let height = max(2, CGFloat(run.duration / 3600) * hourHeight)
                    if intersectsVisible(top: top, height: height) {
                        EventBlock(
                            timerName: run.timerName,
                            duration: run.duration,
                            isInProgress: run.isInProgress,
                            color: blockColor(timerID: run.timerID, name: run.timerName),
                            width: blockWidth,
                            height: height,
                            boundaryOffsets: run.dayBoundaries.map {
                                CGFloat($0.timeIntervalSince(run.start) / 3600) * hourHeight
                            },
                            onTap: selectionID.map { id in { onSelectEntry(id) } }
                        )
                        .offset(x: gutterWidth, y: top)
                    }
                }
            }

            // Edit mode: dim everything and draw the selected run bright, with
            // draggable handles. A completed entry has both start and end handles;
            // the live run has only a start handle (its end is always "now").
            if let entry = editingEntry {
                let bounds = store.neighborBounds(forEntry: entry.id)
                EditingOverlay(
                    entryID: entry.id,
                    color: blockColor(timerID: entry.timerID, name: entry.timerName),
                    // Selected: the full path ("Work/Email"), not just the leaf.
                    name: TimerPath(entry.timerName).rawValue,
                    earliestDay: earliestDay,
                    hourHeight: hourHeight,
                    gutterWidth: gutterWidth,
                    width: width,
                    totalHeight: totalHeight,
                    now: now,
                    initialStart: entry.startedAt,
                    initialEnd: entry.stoppedAt,
                    lowerBound: bounds.lower,
                    upperBound: bounds.upper,
                    editableEnd: true,
                    onCommit: onCommitEdit,
                    onDismiss: onDismissEdit,
                    onHandleDragChanged: onHandleDragChanged,
                    onShowDetails: onEditDetails
                )
                .id(entry.id)
            } else if let run = editingActiveRun {
                let bounds = store.neighborBoundsForActiveRun()
                EditingOverlay(
                    entryID: run.id,
                    color: blockColor(timerID: run.timerID, name: run.timerName),
                    name: TimerPath(run.timerName).rawValue,
                    earliestDay: earliestDay,
                    hourHeight: hourHeight,
                    gutterWidth: gutterWidth,
                    width: width,
                    totalHeight: totalHeight,
                    now: now,
                    initialStart: run.startedAt,
                    initialEnd: now,
                    lowerBound: bounds.lower,
                    upperBound: nil,
                    editableEnd: false,
                    onCommit: onCommitEdit,
                    onDismiss: onDismissEdit,
                    onHandleDragChanged: onHandleDragChanged,
                    onShowDetails: onEditDetails
                )
                .id(run.id)
            }
        }
        .frame(width: width, height: totalHeight, alignment: .topLeading)
    }

    private var blockWidth: CGFloat { max(0, width - gutterWidth - 8) }

    /// Whole runs placed on the continuous timeline (so a midnight-spanning run
    /// is one block), clamped to the loaded range's top.
    private var timelineRuns: [TimelineRun] {
        HistoryLayout.timelineRuns(
            from: visibleEntries, activeRun: store.activeRun, now: now,
            notBefore: earliestDay, calendar: calendar
        )
    }

    /// The completed runs that fall in the windowed day range: only these are
    /// turned into blocks on each layout pass, not the whole history.
    private var visibleEntries: [TimeEntry] {
        guard !visibleRange.isEmpty,
              let from = geometry.date(atHours: geometry.startHours(ofDay: visibleRange.lowerBound)),
              let to = geometry.date(atHours: geometry.startHours(ofDay: visibleRange.upperBound)),
              from < to else { return [] }
        return HistoryLayout.entries(store.entries, overlapping: from..<to)
    }

    /// Absolute Y (content coordinates) of `date` on the continuous timeline.
    private func y(for date: Date) -> CGFloat {
        CGFloat(geometry.hours(at: date)) * hourHeight
    }

    /// Whether a block spanning `[top, top + height]` overlaps the windowed day
    /// range, so off-screen runs (including very tall multi-day ones) are skipped.
    private func intersectsVisible(top: CGFloat, height: CGFloat) -> Bool {
        guard !visibleRange.isEmpty else { return false }
        let visibleTop = CGFloat(geometry.startHours(ofDay: visibleRange.lowerBound)) * hourHeight
        let visibleBottom = CGFloat(geometry.startHours(ofDay: visibleRange.upperBound)) * hourHeight
        return top < visibleBottom && (top + height) > visibleTop
    }

    /// The color for a run: its timer's top-level group color when the timer
    /// still exists, else resolved from the run's recorded path (so a deleted
    /// timer's runs keep their former group color where possible).
    private func blockColor(timerID: UUID, name: String) -> Color {
        if let timer = store.timers.first(where: { $0.id == timerID }) {
            return Color(store.color(for: timer))
        }
        return Color(store.color(forPath: name))
    }
}

// MARK: - One day

/// A single day's grid: a stack of lightweight hour rows (a hairline + hour
/// label each — no large drawing surface, so it's crash-proof at any zoom), one
/// per *elapsed* hour, so a DST day has 23 or 25 rows and stays on the same
/// elapsed-time axis as the runs,
/// a stronger day-boundary line at the top, and the red "now" line on today. The
/// runs themselves are drawn above this by ``TimelineContent`` so they can span
/// day boundaries as single blocks.
private struct DayColumn: View {
    let day: Date
    let isToday: Bool
    let hourHeight: CGFloat
    /// The day's full height: its real length (23/24/25 h) × `hourHeight`.
    let height: CGFloat
    let gutterWidth: CGFloat
    let width: CGFloat
    let now: Date
    let calendar: Calendar
    /// Tapping blank grid passes the tapped time up (to fill the gap).
    let onTapEmpty: (Date) -> Void

    private var blockWidth: CGFloat { max(0, width - gutterWidth - 8) }
    private var nowY: CGFloat { CGFloat(now.timeIntervalSince(day) / 3600) * hourHeight }

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach(TimelineGeometry.hourMarks(forDayStarting: day, calendar: calendar), id: \.self) { mark in
                    HourRow(mark: mark, hourHeight: hourHeight, gutterWidth: gutterWidth, width: width)
                }
            }

            // Stronger day-boundary line at the top.
            Rectangle().fill(Color(.separator)).frame(width: width, height: 1)

            if isToday {
                Rectangle().fill(.red)
                    .frame(width: blockWidth, height: 2)
                    .offset(x: gutterWidth, y: nowY - 1)
                Circle().fill(.red)
                    .frame(width: 8, height: 8)
                    .offset(x: gutterWidth - 4, y: nowY - 4)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .contentShape(Rectangle())
        // Tapping blank grid reports the tapped time; run blocks (drawn above this
        // in TimelineContent) capture their own taps first, so this only fires in
        // empty space.
        .onTapGesture(coordinateSpace: .local) { location in
            onTapEmpty(day.addingTimeInterval(Double(location.y / hourHeight) * 3600))
        }
    }
}

/// One hour's gridline + right-aligned hour label, occupying `hourHeight` points.
private struct HourRow: View {
    /// The instant this row starts; labeled by the local clock at that moment.
    let mark: Date
    let hourHeight: CGFloat
    let gutterWidth: CGFloat
    let width: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(Color(.separator).opacity(0.5))
                .frame(width: max(0, width - gutterWidth), height: 0.5)
                .offset(x: gutterWidth)
            Text(Self.formatter.string(from: mark))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(width: gutterWidth - 8, alignment: .trailing)
                .offset(y: -6)
        }
        .frame(width: width, height: hourHeight, alignment: .topLeading)
    }

    /// Locale-aware hour label (e.g. "9 AM" / "21") in the device time zone, so
    /// a fall-back day shows its repeated hour and a spring-forward day skips one.
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("j")
        return f
    }()
}

// MARK: - Event block

/// A single whole run drawn on the continuous timeline, sized to its exact
/// duration so adjacent runs tile without overlapping. It may span one or more
/// day boundaries; each is drawn as a hairline across the block (in the legible
/// text color) so a midnight-spanning run stays one block with the boundary
/// shown through it. Shows the timer's leaf name + total duration only when the
/// block is tall enough for one line, so short runs render as a clean sliver.
private struct EventBlock: View {
    let timerName: String
    /// The whole run's duration (not clipped to a day).
    let duration: TimeInterval
    let isInProgress: Bool
    let color: Color
    let width: CGFloat
    let height: CGFloat
    /// Y offsets, from the block's top, of the day boundaries crossing this run.
    var boundaryOffsets: [CGFloat] = []
    /// Tapping enters edit mode for this run; `nil` for the (non-editable) live
    /// run, which therefore isn't tappable.
    var onTap: (() -> Void)?

    private var fitsName: Bool { height >= 16 }
    private var cornerRadius: CGFloat { min(6, height / 2) }

    private var displayName: String { TimerPath(timerName).displayName }
    private var durationText: String { DurationFormatter.compact(duration) }

    var body: some View {
        let textColor: Color = isLight(color) ? .black : .white
        Group {
            if fitsName {
                HStack(spacing: 4) {
                    Text(displayName)
                        .fontWeight(.semibold)
                    if isInProgress {
                        Text("· running").opacity(0.9)
                    }
                    Spacer(minLength: 4)
                    // Duration, shown in the upper-right exactly when the name
                    // fits. Higher layout priority so the name truncates first
                    // and the duration stays fully readable in the corner.
                    Text(durationText)
                        .opacity(0.8)
                        .layoutPriority(1)
                }
                .font(.caption)
                .lineLimit(1)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                Color.clear
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .background(color.opacity(isInProgress ? 0.55 : 0.9))
        .foregroundStyle(textColor)
        // Day-boundary lines crossing this run, drawn before the clip so they're
        // masked to the rounded shape. Same color/position as the grid's boundary
        // line under the block, so the boundary reads continuously through it.
        .overlay(alignment: .top) {
            ForEach(Array(boundaryOffsets.enumerated()), id: \.offset) { _, y in
                Rectangle()
                    .fill(textColor.opacity(0.45))
                    .frame(width: width, height: 1)
                    .offset(y: y)
            }
        }
        .clipShape(.rect(cornerRadius: cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius)
                .strokeBorder(color, lineWidth: isInProgress ? 1.5 : 0)
        )
        // Expose each run as one element (e.g. "event-Focus") so UI tests can
        // locate it and measure its on-screen position across a pinch; the label
        // carries the name + duration for VoiceOver and assertions.
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("event-\(displayName)")
        .accessibilityLabel("\(displayName)\(isInProgress ? ", running" : ""), \(durationText)")
        .contentShape(Rectangle())
        .onTapGesture { onTap?() }
    }

    private func isLight(_ color: Color) -> Bool {
        let ui = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (0.299 * r + 0.587 * g + 0.114 * b) > 0.6
    }
}

// MARK: - Editing overlay

/// The edit-mode layer for one run: dims the whole timeline, draws the selected
/// run bright on top, and provides draggable start/end handles. Times are held
/// in local state for live feedback and committed (via ``onCommit``) when a drag
/// ends; tapping the dimmed area calls ``onDismiss``.
private struct EditingOverlay: View {
    let entryID: UUID
    let color: Color
    let name: String
    let earliestDay: Date
    let hourHeight: CGFloat
    let gutterWidth: CGFloat
    let width: CGFloat
    let totalHeight: CGFloat
    let now: Date
    let initialStart: Date
    let initialEnd: Date
    /// Touching edges of the adjacent runs: start can't be dragged before
    /// `lowerBound` (previous run's end) and end can't be dragged past
    /// `upperBound` (next run's start). `nil` = no neighbor on that side.
    let lowerBound: Date?
    let upperBound: Date?
    /// Whether the end is editable. `false` for the live run, whose end is always
    /// "now": then only the start handle is shown and the end stays pinned.
    let editableEnd: Bool
    let onCommit: (UUID, Date, Date) -> Void
    let onDismiss: () -> Void
    /// Reports when a handle drag begins/ends so the timeline can suspend
    /// scrolling for its duration (and resume afterwards).
    let onHandleDragChanged: (Bool) -> Void
    /// Tapping the (already-selected) block opens its details popup.
    let onShowDetails: (UUID) -> Void

    @State private var start: Date
    @State private var end: Date
    /// Time of the handle being dragged, captured at the drag's first change.
    @State private var dragBase: Date?

    init(entryID: UUID, color: Color, name: String, earliestDay: Date, hourHeight: CGFloat,
         gutterWidth: CGFloat, width: CGFloat, totalHeight: CGFloat, now: Date,
         initialStart: Date, initialEnd: Date, lowerBound: Date?, upperBound: Date?,
         editableEnd: Bool,
         onCommit: @escaping (UUID, Date, Date) -> Void, onDismiss: @escaping () -> Void,
         onHandleDragChanged: @escaping (Bool) -> Void,
         onShowDetails: @escaping (UUID) -> Void) {
        self.entryID = entryID; self.color = color; self.name = name
        self.earliestDay = earliestDay; self.hourHeight = hourHeight
        self.gutterWidth = gutterWidth; self.width = width; self.totalHeight = totalHeight
        self.now = now; self.initialStart = initialStart; self.initialEnd = initialEnd
        self.lowerBound = lowerBound; self.upperBound = upperBound
        self.editableEnd = editableEnd
        self.onCommit = onCommit; self.onDismiss = onDismiss
        self.onHandleDragChanged = onHandleDragChanged; self.onShowDetails = onShowDetails
        _start = State(initialValue: initialStart)
        _end = State(initialValue: initialEnd)
    }

    private var blockWidth: CGFloat { max(0, width - gutterWidth - 8) }
    private var textColor: Color { isLight(color) ? .black : .white }
    private func y(_ date: Date) -> CGFloat {
        CGFloat(date.timeIntervalSince(earliestDay) / 3600) * hourHeight
    }

    var body: some View {
        let topY = y(start)
        let botY = y(end)
        let blockHeight = max(4, botY - topY)
        ZStack(alignment: .topLeading) {
            // Dim everything; tap to leave edit mode.
            Color.black.opacity(0.5)
                .frame(width: width, height: totalHeight)
                .contentShape(Rectangle())
                .onTapGesture { onDismiss() }
                .accessibilityIdentifier("edit-dim")

            // The run, bright, on top of the dim.
            VStack(alignment: .leading, spacing: 0) {
                if blockHeight >= 16 {
                    Text(name)
                        .font(.caption).fontWeight(.semibold)
                        .foregroundStyle(textColor)
                        .lineLimit(1)
                        .padding(.horizontal, 6).padding(.top, 3)
                }
                Spacer(minLength: 0)
            }
            .frame(width: blockWidth, height: blockHeight, alignment: .topLeading)
            .background(color)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .offset(x: gutterWidth, y: topY)
            .accessibilityIdentifier("editing-block")
            // Tap the already-selected block to open its details popup.
            .onTapGesture { onShowDetails(entryID) }

            handle(isTop: true, atY: topY, time: start)
            // The live run's end is fixed at "now", so it has no end handle.
            if editableEnd {
                handle(isTop: false, atY: botY, time: end)
            }
        }
    }

    /// A draggable grab strip (44pt tall, centered on the edge) with a knob and a
    /// time bubble. Dragging adjusts the corresponding end of the run.
    private func handle(isTop: Bool, atY: CGFloat, time: Date) -> some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(color)
                .frame(width: blockWidth, height: 3)
                .offset(x: gutterWidth, y: 22 - 1.5)
            Circle().fill(Color(.systemBackground))
                .overlay(Circle().strokeBorder(color, lineWidth: 3))
                .frame(width: 22, height: 22)
                .offset(x: gutterWidth - 6, y: 22 - 11)
            Text(Self.timeFormatter.string(from: time))
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 5).padding(.vertical, 2)
                .background(Capsule().fill(color))
                .foregroundStyle(textColor)
                .fixedSize()
                .offset(x: gutterWidth + 22, y: isTop ? 0 : 22)
        }
        .frame(width: width, height: 44, alignment: .topLeading)
        .contentShape(Rectangle())
        .offset(x: 0, y: atY - 22)
        // A real drag (>4pt) resizes; a tap opens details — so even a tiny block
        // whose body is fully covered by the handles can still be tapped through
        // to its delete/reassign popup.
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { value in
                    // First movement of the drag: suspend timeline scrolling.
                    if dragBase == nil { onHandleDragChanged(true) }
                    drag(isTop: isTop, dy: value.translation.height)
                }
                .onEnded { _ in
                    dragBase = nil
                    onHandleDragChanged(false)
                    onCommit(entryID, start, end)
                }
        )
        .onTapGesture { onShowDetails(entryID) }
        .accessibilityIdentifier(isTop ? "edit-handle-start" : "edit-handle-end")
    }

    private func drag(isTop: Bool, dy: CGFloat) {
        let base = dragBase ?? (isTop ? start : end)
        if dragBase == nil { dragBase = base }
        let proposed = snapToMinute(base.addingTimeInterval(Double(dy / hourHeight) * 3600))
        // The same limits the store applies when the edit is committed
        // (`RunEditing`): never across a neighboring run, and a minute long
        // where the neighbors leave room.
        if isTop {
            // Also not above the top of the timeline.
            start = RunEditing.start(
                proposed: proposed, end: end,
                lowerBound: max(lowerBound ?? earliestDay, earliestDay)
            )
        } else {
            // Also not past "now".
            end = RunEditing.end(
                proposed: proposed, start: start,
                upperBound: min(upperBound ?? now, now)
            )
        }
    }

    private func snapToMinute(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded() * 60)
    }

    private func isLight(_ color: Color) -> Bool {
        let ui = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (0.299 * r + 0.587 * g + 0.114 * b) > 0.6
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("jmm"); return f
    }()
}

// MARK: - Block details popup

/// Identifiable wrapper so an entry id can drive a `.sheet(item:)`.
private struct EntryRef: Identifiable { let id: UUID }

/// The details popup for a run, opened by tapping a block while editing it.
/// Reassign the run by browsing the same folder UI as the home screen, or
/// delete it.
private struct BlockDetailsSheet: View {
    let entryID: UUID
    /// Called after a delete so the caller can also leave edit mode.
    let onDeleted: () -> Void

    @EnvironmentObject private var store: TimecardStore
    @Environment(\.dismiss) private var dismiss

    private var entry: TimeEntry? { store.entries.first { $0.id == entryID } }
    /// True when this popup is for the currently-running run rather than a
    /// completed entry — deleting it stops the timer, and reassigning changes
    /// which timer is running.
    private var isActiveRun: Bool { store.activeRun?.id == entryID }
    private var currentTimerID: UUID? {
        entry?.timerID ?? (isActiveRun ? store.activeRun?.timerID : nil)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TimerPickerView(currentTimerID: currentTimerID) { timerID in
                    if isActiveRun {
                        store.reassignActiveRun(toTimer: timerID)
                    } else {
                        store.reassignEntry(entryID, toTimer: timerID)
                    }
                    dismiss()
                }

                Divider()
                Button(role: .destructive) {
                    if isActiveRun {
                        // Delete of the running run = stop the timer and discard
                        // the run without recording it.
                        store.discardActiveRun()
                    } else {
                        store.deleteEntry(entryID)
                    }
                    onDeleted()
                    dismiss()
                } label: {
                    Label(isActiveRun ? "Delete & Stop Timer" : "Delete Entry", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .padding()
                .accessibilityIdentifier("delete-entry")
            }
            .navigationTitle(isActiveRun ? "Running Timer" : "Change Timer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.large, .medium])
    }
}

/// A folder-browsing timer picker that mirrors the home screen's drill-down UI:
/// folder cells to open subfolders (with a breadcrumb back out) and timer
/// buttons to pick. Reuses ``FolderCell`` / ``TimerButton``.
private struct TimerPickerView: View {
    @EnvironmentObject private var store: TimecardStore
    /// The run's current timer, highlighted so it's clear what's assigned.
    let currentTimerID: UUID?
    let onPick: (UUID) -> Void

    @State private var browsePath: [String] = []

    var body: some View {
        VStack(spacing: 0) {
            if !browsePath.isEmpty {
                breadcrumb
                Divider()
            }
            ScrollView {
                let contents = store.contents(ofFolder: browsePath)
                if contents.isEmpty {
                    Text("No timers here.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                } else {
                    AdaptiveGrid {
                        ForEach(contents.items) { item in
                            switch item {
                            case .subfolder(let name):
                                let childPath = browsePath + [name]
                                FolderCell(
                                    name: name,
                                    folderColor: store.color(forPath: childPath.joined(separator: "/"))
                                ) {
                                    browsePath = childPath
                                }
                            case .timer(let timer):
                                TimerButton(
                                    timer: timer,
                                    isActive: timer.id == currentTimerID,
                                    timerColor: store.color(for: timer),
                                    subtitleOverride: timer.id == currentTimerID ? "Current" : "Tap to assign"
                                ) {
                                    onPick(timer.id)
                                }
                            }
                        }
                    }
                    .padding()
                }
            }
            // A new scroll view per folder, so each opens at its top (as on Home).
            .id(browsePath)
        }
    }

    private var breadcrumb: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Button {
                    if !browsePath.isEmpty { browsePath.removeLast() }
                } label: {
                    Label("Back", systemImage: "chevron.left").font(.subheadline.weight(.medium))
                }
                Divider().frame(height: 16)
                Button("Home") { browsePath.removeAll() }.font(.subheadline)
                ForEach(Array(browsePath.enumerated()), id: \.offset) { index, component in
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                    Button(component) { browsePath = Array(browsePath.prefix(index + 1)) }
                        .font(.subheadline)
                        .foregroundStyle(index == browsePath.count - 1 ? Color.primary : Color.accentColor)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }
}

#Preview {
    HistoryView()
        .environmentObject(TimecardStore.previewStore(running: true))
}
