import SwiftUI
import UIKit
import TimecardKit

/// The history screen (page 2, to the right of Home).
///
/// A vertical, Calendar-style timeline: every day is a full 24-hour grid (the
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

    /// Points per hour on the time axis; adjustable via pinch-to-zoom.
    @State private var hourHeight: CGFloat = 56
    private let minHourHeight: CGFloat = 16
    private let maxHourHeight: CGFloat = 220
    private let gutterWidth: CGFloat = 58

    private let calendar = Calendar.current

    /// Current time; refreshed on appear / foreground and when tapping "Now".
    @State private var now = Date()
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
                days: days,
                hourHeight: $hourHeight,
                minHourHeight: minHourHeight,
                maxHourHeight: maxHourHeight,
                gutterWidth: gutterWidth,
                now: now,
                calendar: calendar,
                store: store,
                topDayIndex: $topDayIndex,
                onNeedOlderDays: loadOlderDays,
                scrollToNowToken: scrollToNowToken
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
        .onAppear { now = Date() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { now = Date() }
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
    let days: [Date]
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
        private var lastDayCount = 0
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

        private var dayHeight: CGFloat { 24 * currentHourHeight }
        private var contentHeight: CGFloat { CGFloat(parent.days.count) * dayHeight }

        // MARK: Layout

        /// Pushes the current days/density into the hosting view and resizes the
        /// scroll content. Never touches the scroll offset.
        private func relayout(width: CGFloat) {
            host.rootView = AnyView(
                TimelineContent(
                    days: parent.days,
                    hourHeight: currentHourHeight,
                    gutterWidth: parent.gutterWidth,
                    width: width,
                    now: parent.now,
                    calendar: parent.calendar,
                    store: parent.store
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
            relayout(width: scrollView.bounds.width)

            // Keep the viewport steady when older days are prepended at the top.
            if lastDayCount > 0, parent.days.count > lastDayCount {
                let added = parent.days.count - lastDayCount
                scrollView.contentOffset.y += CGFloat(added) * dayHeight
            }
            lastDayCount = parent.days.count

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
            guard let scrollView, !parent.days.isEmpty else { return }
            let todayIndex = parent.days.count - 1
            let midnight = parent.calendar.startOfDay(for: parent.now)
            let nowHours = parent.now.timeIntervalSince(midnight) / 3600
            let nowContentY = (CGFloat(todayIndex) * 24 + CGFloat(nowHours)) * currentHourHeight
            let target = clampedOffset(nowContentY - scrollView.bounds.height * 0.85)
            scrollView.setContentOffset(CGPoint(x: 0, y: target), animated: animated)
        }

        /// Reports which day sits at the top of the viewport, for the header bar.
        private func reportTopDay() {
            guard let scrollView, currentHourHeight > 0, !parent.days.isEmpty else { return }
            var idx = Int((scrollView.contentOffset.y + 1) / dayHeight)
            idx = min(parent.days.count - 1, max(0, idx))
            guard idx != lastReportedTopDay else { return }
            lastReportedTopDay = idx
            DispatchQueue.main.async { self.parent.topDayIndex = idx }
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard !isPinching else { return }
            reportTopDay()
            // Near the top edge, ask for older days.
            if scrollView.contentOffset.y < scrollView.bounds.height * 0.5 {
                parent.onNeedOlderDays()
            }
        }

        // MARK: Pinch-to-zoom

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard let scrollView else { return }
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

/// A plain vertical stack of full-day columns, rendered at a fixed width and the
/// current density. Lives inside the `UIScrollView`'s hosting view.
private struct TimelineContent: View {
    let days: [Date]
    let hourHeight: CGFloat
    let gutterWidth: CGFloat
    let width: CGFloat
    let now: Date
    let calendar: Calendar
    let store: TimecardStore

    var body: some View {
        VStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                DayColumn(
                    day: day,
                    isToday: calendar.isDate(day, inSameDayAs: now),
                    hourHeight: hourHeight,
                    gutterWidth: gutterWidth,
                    width: width,
                    now: now,
                    events: HistoryLayout.events(
                        from: store.entries, activeRun: store.activeRun, now: now,
                        onDayStarting: day, calendar: calendar
                    ),
                    colorFor: color(for:)
                )
                .frame(width: width, height: 24 * hourHeight)
            }
        }
        .frame(width: width)
    }

    private func color(for event: DayEvent) -> Color {
        if let timer = store.timers.first(where: { $0.id == event.timerID }) {
            return Color(timer.color)
        }
        return Color(.systemGray)
    }
}

// MARK: - One day

/// A single day's 24-hour column: the hour grid + labels (drawn with a `Canvas`
/// so the whole grid is one view), a labeled boundary line at midnight, the red
/// "now" line on today, and the day's runs as ``EventBlock`` views.
private struct DayColumn: View {
    let day: Date
    let isToday: Bool
    let hourHeight: CGFloat
    let gutterWidth: CGFloat
    let width: CGFloat
    let now: Date
    let events: [DayEvent]
    let colorFor: (DayEvent) -> Color

    private var blockWidth: CGFloat { max(0, width - gutterWidth - 8) }
    private var nowY: CGFloat { CGFloat(now.timeIntervalSince(day) / 3600) * hourHeight }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, size in
                let lineColor = Color(.separator).opacity(0.5)
                for hour in 0...24 {
                    let y = CGFloat(hour) * hourHeight
                    var line = Path()
                    line.move(to: CGPoint(x: gutterWidth, y: y))
                    line.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(line, with: .color(lineColor), lineWidth: 0.5)
                    if hour < 24 {
                        let label = Text(Self.hourLabel(hour))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        context.draw(label, at: CGPoint(x: gutterWidth - 6, y: y + 2), anchor: .topTrailing)
                    }
                }
                // Stronger day-boundary line at the top.
                var boundary = Path()
                boundary.move(to: CGPoint(x: 0, y: 0.5))
                boundary.addLine(to: CGPoint(x: size.width, y: 0.5))
                context.stroke(boundary, with: .color(Color(.separator)), lineWidth: 1)
                // Red "now" line on today.
                if isToday {
                    var nowLine = Path()
                    nowLine.move(to: CGPoint(x: gutterWidth, y: nowY))
                    nowLine.addLine(to: CGPoint(x: size.width, y: nowY))
                    context.stroke(nowLine, with: .color(.red), lineWidth: 2)
                    context.fill(
                        Path(ellipseIn: CGRect(x: gutterWidth - 4, y: nowY - 4, width: 8, height: 8)),
                        with: .color(.red)
                    )
                }
            }

            ForEach(events) { event in
                EventBlock(
                    event: event,
                    color: colorFor(event),
                    width: blockWidth,
                    height: max(2, CGFloat(event.duration / 3600) * hourHeight)
                )
                .offset(x: gutterWidth, y: CGFloat(event.start.timeIntervalSince(day) / 3600) * hourHeight)
            }
        }
        .frame(width: width, height: 24 * hourHeight, alignment: .topLeading)
    }

    /// Locale-aware hour label (e.g. "9 AM" / "21"), computed via a GMT-anchored
    /// formatter so `hour` maps cleanly regardless of device time zone.
    private static func hourLabel(_ hour: Int) -> String {
        formatter.string(from: Date(timeIntervalSince1970: TimeInterval(hour) * 3600))
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "GMT")
        f.setLocalizedDateFormatFromTemplate("j")
        return f
    }()
}

// MARK: - Event block

/// A single run drawn on the timeline, sized to its exact duration so adjacent
/// runs tile without overlapping. Shows the timer's leaf name only when the block
/// is tall enough for one line, so short runs render as a clean colored sliver.
private struct EventBlock: View {
    let event: DayEvent
    let color: Color
    let width: CGFloat
    let height: CGFloat

    private var fitsName: Bool { height >= 16 }
    private var cornerRadius: CGFloat { min(6, height / 2) }

    var body: some View {
        let textColor: Color = isLight(color) ? .black : .white
        Group {
            if fitsName {
                HStack(spacing: 4) {
                    Text(TimerPath(event.timerName).displayName)
                        .fontWeight(.semibold)
                    if event.isInProgress {
                        Text("· running").opacity(0.9)
                    }
                    Spacer(minLength: 0)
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
        .background(color.opacity(event.isInProgress ? 0.55 : 0.9))
        .foregroundStyle(textColor)
        .clipShape(.rect(cornerRadius: cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius)
                .strokeBorder(color, lineWidth: event.isInProgress ? 1.5 : 0)
        )
        // Expose each run as one element (e.g. "event-Focus") so UI tests can
        // locate it and measure its on-screen position across a pinch.
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("event-\(TimerPath(event.timerName).displayName)")
    }

    private func isLight(_ color: Color) -> Bool {
        let ui = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (0.299 * r + 0.587 * g + 0.114 * b) > 0.6
    }
}

#Preview {
    HistoryView()
        .environmentObject(TimecardStore.previewStore(running: true))
}
