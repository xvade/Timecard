import SwiftUI
import TimecardKit

/// Coordinate space and anchor id used to keep pinch-to-zoom centered on the
/// point under the fingers (rather than the top of the scroll view).
private let histViewportSpace = "histViewport"
private let focalAnchorID = "histFocalAnchor"
private let nowAnchorID = "histNow"

/// Reports each visible day's body top in viewport coordinates, so a pinch can
/// work out which day + time-of-day is under the fingers.
private struct DayTopKey: PreferenceKey {
    static let defaultValue: [Date: CGFloat] = [:]
    static func reduce(value: inout [Date: CGFloat], nextValue: () -> [Date: CGFloat]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// The history screen (page 2, to the right of Home).
///
/// A vertical, Calendar-style single-day timeline: each day is a full 24-hour
/// grid (today's hours after "now" are just empty grid) with timer runs drawn as
/// colored blocks in a single column — they never overlap because only one timer
/// runs at a time. The view opens scrolled to "now."
/// Day headers are pinned, so the day you're looking at stays labeled at the top
/// and also marks the boundary between days. Scrolling up loads older days
/// indefinitely (the prior top day is re-pinned after each prepend so the view
/// doesn't jump). Pinch to change the hour density; as runs grow they show their
/// name, and as they shrink the name drops off.
struct HistoryView: View {
    @EnvironmentObject private var store: TimecardStore
    @Environment(\.scenePhase) private var scenePhase

    /// Points per hour on the time axis; adjustable via pinch-to-zoom. As this
    /// grows, runs render taller and their names appear once they're tall enough
    /// (see `EventBlock`); as it shrinks, names drop off the small blocks.
    @State private var hourHeight: CGFloat = 56
    /// Pinch-zoom bounds for `hourHeight` (dense ↔ spacious).
    private let minHourHeight: CGFloat = 16
    private let maxHourHeight: CGFloat = 220
    /// `hourHeight` captured at the start of a pinch, so scaling is relative to
    /// where the gesture began rather than compounding each frame.
    @State private var pinchBaseHeight: CGFloat?
    /// Each visible day's body top in viewport points (kept current via a
    /// preference); read at the start of a pinch to locate the focal point.
    @State private var dayTops: [Date: CGFloat] = [:]
    /// The pinch focal point, captured at gesture start: which day and how many
    /// hours into it sit under the fingers, plus where that is in the viewport
    /// (0 = top … 1 = bottom). A zero-height anchor is placed here and kept put
    /// while zooming.
    @State private var focalDay: Date?
    @State private var focalHourInDay: CGFloat = 0
    @State private var focalFraction: CGFloat = 0.5
    /// Width of the leading hour-label gutter.
    private let gutterWidth: CGFloat = 58

    private let calendar = Calendar.current
    private let bottomAnchorID = "history-bottom"

    /// Current time, used to clip "today" and size the in-progress block.
    /// Refreshed when the view appears / returns to the foreground.
    @State private var now = Date()
    /// Oldest day currently loaded (local midnight). Extended as the user scrolls
    /// up. Starts with just a few days so the initial content stays small enough
    /// for `defaultScrollAnchor(.bottom)` to position reliably even when zoomed
    /// in; more days load on demand as you scroll up.
    @State private var earliestDay = Calendar.current.date(
        byAdding: .day, value: -3, to: Calendar.current.startOfDay(for: Date())
    )!
    /// Guards against repeated prepends from the loader appearing multiple times.
    @State private var loadingMore = false
    /// Becomes true shortly after first appearance. Until then the top loader is
    /// inert, so it can't prepend days while the scroll view is still settling on
    /// its initial bottom position (which would strand us up in the past).
    @State private var readyToLoadMore = false
    /// Whether we've performed the initial scroll-to-now yet.
    @State private var didInitialScroll = false
    /// The day to re-pin to the top after a prepend, so loading older days
    /// doesn't visually jump the content.
    @State private var anchorAfterLoad: Date?

    /// Midnight of the current day.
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

    private var isEmptyHistory: Bool {
        store.entries.isEmpty && store.activeRun == nil
    }

    var body: some View {
        // The outer GeometryReader supplies the viewport height, used to turn the
        // pinch location into a fraction of the screen for re-anchoring.
        GeometryReader { outer in
            // No navigation bar/title: the pinned day header rises to the top of
            // the screen (just below the status bar), which is roomier and shows
            // the day being viewed. The "Now" action lives in that header.
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                        // Reaching the top loads more (older) days. Lazily created,
                        // so it doesn't fire until you actually scroll up here.
                        loaderRow

                        ForEach(days, id: \.self) { day in
                            Section {
                                dayColumn(for: day)
                            } header: {
                                DayHeader(day: day, isToday: calendar.isDate(day, inSameDayAs: today))
                            }
                            .id(day)
                        }

                        Color.clear.frame(height: 1).id(bottomAnchorID)
                    }
                }
                .coordinateSpace(.named(histViewportSpace))
                // Freeze the measured day positions during a pinch (we only need
                // them at gesture start), so the live zoom can't feed back into them.
                .onPreferenceChange(DayTopKey.self) { if focalDay == nil { dayTops = $0 } }
                // Position is managed manually (see below) rather than with
                // defaultScrollAnchor, which proved unreliable with tall lazy content.
                .onAppear { performInitialScrollIfNeeded(proxy) }
                .onChange(of: earliestDay) {
                    // After prepending older days, re-pin the day that was at the
                    // top so the viewport doesn't jump.
                    guard let anchor = anchorAfterLoad else { return }
                    anchorAfterLoad = nil
                    DispatchQueue.main.async { proxy.scrollTo(anchor, anchor: .top) }
                }
                // Pinch the timeline to change the hour density, re-laying out
                // live and centered on the point under the fingers.
                .simultaneousGesture(zoomGesture(proxy, viewportHeight: outer.size.height))
                // A single "Now" control, floating over the pinned day header
                // (always at the top), so it appears exactly once no matter how
                // many day headers are on screen.
                .overlay(alignment: .topTrailing) {
                    Button("Now") {
                        now = Date()
                        withAnimation { scrollToNow(proxy) }
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.trailing, 16)
                    .padding(.top, 12)
                }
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
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { now = Date() }
        }
    }

    // MARK: Zoom

    /// Pinch-to-zoom that re-lays out the timeline at a new hour density live,
    /// keeping the point under the fingers fixed on screen.
    ///
    /// On the first change we capture the focal point (which day + time-of-day is
    /// under the fingers, from the measured day positions) and where it sits in
    /// the viewport. A zero-height anchor is rendered at that exact time (see
    /// ``dayColumn(for:)``); each change sets the new `hourHeight` and scrolls
    /// that anchor back to the same viewport fraction in the same update, so the
    /// content appears to zoom around the fingers. The scroll view's own panning
    /// is disabled meanwhile (see `.scrollDisabled`) so it can't fight us.
    private func zoomGesture(_ proxy: ScrollViewProxy, viewportHeight: CGFloat) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if pinchBaseHeight == nil {
                    let base = hourHeight
                    pinchBaseHeight = base
                    let focalY = value.startLocation.y
                    focalFraction = viewportHeight > 0 ? min(1, max(0, focalY / viewportHeight)) : 0.5
                    // The focal day is the lowest one whose body starts at or
                    // above the touch; the offset into it gives the time.
                    if let (day, top) = dayTops.filter({ $0.value <= focalY })
                        .max(by: { $0.value < $1.value }) {
                        focalDay = day
                        focalHourInDay = max(0, (focalY - top) / base)
                    } else {
                        focalDay = days.first
                        focalHourInDay = 0
                    }
                }
                recenterFocal(proxy, magnification: value.magnification)
            }
            .onEnded { value in
                recenterFocal(proxy, magnification: value.magnification)
                pinchBaseHeight = nil
                // Drop the focal anchor once the final scroll has been applied.
                DispatchQueue.main.async { focalDay = nil }
            }
    }

    /// Applies the new density and re-pins the focal anchor under the fingers, in
    /// one update so the focal day can't derender before we scroll to it.
    private func recenterFocal(_ proxy: ScrollViewProxy, magnification: CGFloat) {
        guard let base = pinchBaseHeight else { return }
        hourHeight = base * clampedScale(magnification, base: base)
        proxy.scrollTo(focalAnchorID, anchor: UnitPoint(x: 0.5, y: focalFraction))
    }

    /// Clamps a pinch magnification so the committed `hourHeight` (base × scale)
    /// stays within `[minHourHeight, maxHourHeight]`.
    private func clampedScale(_ magnification: CGFloat, base: CGFloat?) -> CGFloat {
        guard let base, base > 0 else { return 1 }
        return min(maxHourHeight / base, max(minHourHeight / base, magnification))
    }

    // MARK: Loader

    private var loaderRow: some View {
        ProgressView()
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .onAppear(perform: loadMorePast)
    }

    private func loadMorePast() {
        // Never prepend mid-pinch — that would scroll the content and fight the
        // zoom. (focalDay is non-nil only during a pinch.)
        guard readyToLoadMore, !loadingMore, focalDay == nil else { return }
        loadingMore = true
        // Remember the current top day so we can re-pin it after the prepend
        // (handled in onChange(of: earliestDay)).
        anchorAfterLoad = earliestDay
        if let older = calendar.date(byAdding: .day, value: -30, to: earliestDay) {
            earliestDay = older
        }
        // Let layout settle before allowing another prepend.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { loadingMore = false }
    }

    /// Scrolls to "now" (the bottom) on first appearance, then enables the top
    /// loader. Done explicitly because the content can be very tall when zoomed
    /// in. Two attempts cover the case where the first runs before layout.
    private func performInitialScrollIfNeeded(_ proxy: ScrollViewProxy) {
        now = Date()
        guard !didInitialScroll else { return }
        didInitialScroll = true
        DispatchQueue.main.async { self.scrollToNow(proxy) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            self.scrollToNow(proxy)
            self.readyToLoadMore = true
        }
    }

    /// Scrolls so "now" sits near the bottom of the viewport (recent past above,
    /// a little of today's remaining grid below). First jumps to the end marker
    /// so today's (lazy) section is materialized, then targets the now anchor
    /// inside it.
    private func scrollToNow(_ proxy: ScrollViewProxy) {
        proxy.scrollTo(bottomAnchorID, anchor: .bottom)
        DispatchQueue.main.async {
            proxy.scrollTo(nowAnchorID, anchor: UnitPoint(x: 0.5, y: 0.85))
        }
    }

    // MARK: One day's timeline

    private func dayColumn(for day: Date) -> some View {
        let isToday = calendar.isDate(day, inSameDayAs: today)
        // Every day renders its full 24 hours (Calendar-style). Today is not
        // clipped at "now" — the hours after now are just empty grid, not blank
        // space — which also gives the pinch re-center room below "now" so it
        // doesn't hit the content's bottom bound and jitter.
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        let totalSeconds = max(3600, dayEnd.timeIntervalSince(day))
        let totalHeight = CGFloat(totalSeconds / 3600) * hourHeight
        let nowY = CGFloat(now.timeIntervalSince(day) / 3600) * hourHeight
        let events = HistoryLayout.events(
            from: store.entries, activeRun: store.activeRun, now: now,
            onDayStarting: day, calendar: calendar
        )

        return GeometryReader { geo in
            let blockWidth = max(0, geo.size.width - gutterWidth - 8)
            ZStack(alignment: .topLeading) {
                hourGrid(until: totalSeconds, width: geo.size.width)

                ForEach(events) { event in
                    EventBlock(event: event, color: color(for: event),
                               width: blockWidth, height: blockHeight(for: event))
                        .offset(x: gutterWidth, y: yOffset(of: event.start, in: day))
                }

                if isToday {
                    nowIndicator(width: geo.size.width, y: nowY)
                    // Layout anchor at "now", used by the initial scroll and the
                    // "Now" button to land at the present.
                    layoutAnchor(nowAnchorID, atHeight: nowY)
                }

                // Layout anchor at the pinch focal time; the zoom scrolls this
                // back under the fingers. It must be placed by *layout* (a spacer
                // of the right height) — not `.offset` — because scrollTo uses
                // layout frames, and an offset-positioned view reports the day top.
                if focalDay == day {
                    layoutAnchor(focalAnchorID, atHeight: focalHourInDay * hourHeight)
                }
            }
        }
        .frame(height: totalHeight)
        // Report this day's body top in viewport coordinates for focal detection.
        .background(
            GeometryReader { geo in
                Color.clear.preference(
                    key: DayTopKey.self,
                    value: [day: geo.frame(in: .named(histViewportSpace)).minY]
                )
            }
        )
    }

    /// A zero-height view pinned by layout at `atHeight` points from the day's
    /// top, tagged with `id` so ScrollViewReader can scroll to that exact time.
    private func layoutAnchor(_ id: String, atHeight height: CGFloat) -> some View {
        VStack(spacing: 0) {
            Color.clear.frame(width: 1, height: max(0, height))
            Color.clear.frame(width: 1, height: 1).id(id)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// Hour gridlines + labels from midnight up to the day's end.
    private func hourGrid(until totalSeconds: TimeInterval, width: CGFloat) -> some View {
        let lastHour = Int(ceil(totalSeconds / 3600))
        return ForEach(0...max(0, lastHour), id: \.self) { hour in
            let y = CGFloat(hour) * hourHeight
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(Color(.separator).opacity(0.5))
                    .frame(height: 1)
                    .offset(x: gutterWidth, y: y)
                Text(Self.hourFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(hour) * 3600), in: .gmt))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(width: gutterWidth - 8, alignment: .trailing)
                    .offset(x: 0, y: y - 6)
            }
        }
    }

    /// Calendar-style red "now" line at the current time within today.
    private func nowIndicator(width: CGFloat, y: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Circle().fill(.red).frame(width: 8, height: 8)
                .offset(x: gutterWidth - 4, y: y - 4)
            Rectangle().fill(.red).frame(height: 2)
                .offset(x: gutterWidth, y: y - 1)
        }
    }

    // MARK: Geometry helpers

    private func yOffset(of date: Date, in day: Date) -> CGFloat {
        CGFloat(date.timeIntervalSince(day) / 3600) * hourHeight
    }

    /// Proportional to the run's real duration so consecutive runs tile exactly
    /// (no overlap). A tiny floor keeps a very short run as a visible hairline.
    private func blockHeight(for event: DayEvent) -> CGFloat {
        max(2, CGFloat(event.duration / 3600) * hourHeight)
    }

    /// The run's color from its (possibly since-deleted) timer; gray fallback.
    private func color(for event: DayEvent) -> Color {
        if let timer = store.timers.first(where: { $0.id == event.timerID }) {
            return Color(timer.color)
        }
        return Color(.systemGray)
    }

    // MARK: Formatters

    static let hourFormatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("j") // locale-aware hour (e.g. "9 AM" / "21")
        return f
    }()
}

private extension DateFormatter {
    /// Formats a "seconds since midnight" instant for the gutter, fixed to GMT so
    /// `hour * 3600` maps cleanly to the labeled hour regardless of the device
    /// time zone.
    func string(from date: Date, in timeZone: TimeZone) -> String {
        let copy = self.copy() as! DateFormatter
        copy.timeZone = timeZone
        return copy.string(from: date)
    }
}

private extension TimeZone {
    static let gmt = TimeZone(identifier: "GMT")!
}

// MARK: - Day header (pinned)

/// The pinned section header: clearly marks the day boundary and, because it
/// pins to the top while scrolling, shows the day currently being viewed.
private struct DayHeader: View {
    let day: Date
    let isToday: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(Self.relative(day, isToday: isToday))
                .font(.title3.weight(.semibold))
            Text(Self.dateFormatter.string(from: day))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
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

// MARK: - Event block

/// A single run drawn on the timeline, sized to its exact duration so adjacent
/// runs tile without overlapping. The block shows only the timer's leaf name —
/// and only when it's tall enough to fit one line — so short runs render as a
/// clean colored sliver instead of spilling text onto their neighbors. Content
/// is clipped to the block's rounded rectangle.
private struct EventBlock: View {
    let event: DayEvent
    let color: Color
    let width: CGFloat
    let height: CGFloat

    /// Minimum block height that can legibly hold one line of the name.
    private var fitsName: Bool { height >= 16 }
    /// Keep the corner radius from looking oversized on very short blocks.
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

    /// Rough perceptual lightness to pick a legible text color.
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
