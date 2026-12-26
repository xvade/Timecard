# Agent notes: Timecard

Timecard is a single-tasking iOS 17+ time tracker (SwiftUI, no third-party
dependencies). `README.md` is the detailed feature spec and design-notes doc. Keep it in
sync when behavior changes. `TODO.md` is the work queue: tick items there as they land.

## Commands

```sh
# Unit tests (TimecardKit; runs on the macOS host, no simulator needed — fastest loop)
cd TimecardKit && swift test
swift test --filter TimecardStoreTests                 # one test class
swift test --filter TimecardStoreTests/testSomething   # one test

# Build the app / run UI tests (simulator required)
xcodebuild build -scheme Timecard -destination 'platform=iOS Simulator,name=iPhone 17'
xcodebuild test  -scheme Timecard -destination 'platform=iOS Simulator,name=iPhone 17'
xcodebuild test  -scheme Timecard -destination 'platform=iOS Simulator,name=iPhone 17' \
  -only-testing:TimecardUITests/HistoryZoomUITests     # one UI test class (append /testName for one test)
```

The `Timecard` scheme runs only the UI tests (53 of them, about 14 minutes: each relaunches
the app; run one class with `-only-testing:` while working); the unit tests run
only through `swift test`.

Screenshot of the running app with the seed data:

```sh
SIMCTL_CHILD_UITEST=1 xcrun simctl launch "iPhone 17" com.vantuyl.Timecard
xcrun simctl io "iPhone 17" screenshot <file>
```

There is no linter or formatter configured.

## Architecture

There are two layers, and the split between them is strict:

- **`TimecardKit/`**: a local Swift package that holds the whole model and every rule, with no
  UI. `TimecardStore` (an `ObservableObject`) is the single source of truth: views and intents
  call its methods and never mutate `TimecardData` directly. Each mutation ends in `persist()`,
  which saves through a `TimecardStorage` protocol (file-backed or in-memory) and then runs the
  injected `BackupWriter`s. The store takes an injectable `now` clock, so all timing rules are
  unit-tested deterministically. Put new behavior here, with tests, and not in views.
- **`Timecard/`**: the SwiftUI app target, kept as a thin view layer.
  - `AppStore.shared` is the one store instance. The UI (`TimecardApp`) and the App Intents
    (`TimecardIntents.swift`, for Shortcuts and Siri) share it. The app calls `store.reload()`
    on returning to the foreground, to pick up changes an intent wrote while the app was
    suspended.
  - `HistoryView` is the most complex file. It is a calendar-style timeline built on a
    `UIScrollView` wrapper (not a SwiftUI `ScrollView`), so pinch-zoom can drive the scroll
    offset every frame. Its layout math lives in `TimecardKit/HistoryLayout.swift` and
    `TimelineGeometry.swift`. Everything on the timeline (blocks, day grids, the "now" line,
    taps) must be positioned by elapsed time through `TimelineGeometry`. Never assume a day
    is 24 hours, because DST days are 23 or 25.
    The running block is drawn at its real length (a minute at least), so it can be too
    thin to tap. Its tap target is the blank timeline below the "now" line: a blank tap
    asks `store.runningRunID(forTapAt:now:)` first and `createGapFillEntry` second.
    `TimelineContent.roomBelowToday` keeps blank points below the end of today so that
    target exists late in the day; it is added to the content height after the days,
    in points, and is not part of `TimelineGeometry`.
  - `UITestSupport`: launching with env `UITEST=1` swaps in an in-memory store seeded with
    fixed data. The UI tests depend on the specific runs in `seed()` (for example the
    `event-Focus` block, the 1-minute "Quick" run, and the run that crosses midnight).
    Changing the seed can break those tests. The seed is placed relative to "now": keep
    its runs from overlapping at any hour of the day. `UITEST_SEED=crowdedRoot` picks a
    root long enough to scroll and `UITEST_SEED=andTree` one with an "and" node
    (`School`) and a folder of folders (`Projects`), and `UITEST_SEED=empty` nothing at
    all; `UITEST_BACKUP=1` gives the app an automatic backup to find (with `empty`:
    the "A backup was found" card, `restore-found-backup`); `UITEST_STORAGE=unreadable` /
    `unwritable` makes loading / saving fail, and `UITEST_LOGS=unwritable` every mood,
    focus, med and misc write, to reach the screens that report those failures.
  - Views find elements in UI tests by accessibility identifier (`timer-<leaf>`,
    `folder-<name>` (also an "and" node), `choice-<label>` (an option of an "and" node),
    `event-<leaf>`, `edit-…`, `mood-<value>`, `med-…`, `misc-…`); keep them stable or
    update the tests.
  - Home's grid is `PagedGrid`: three columns, no scrolling, bottom row back / home /
    more (`nav-back`, `nav-home`, `nav-more`). What has been picked (node ids), which
    page is showing and what back undoes is `BrowseTrail` in the kit; what those picks
    lead to is `TimerTree.walk`; how items split into pages is `GridPaging`. Home must
    not work out the and-or flow itself.
  - `EditTimersView` is the tree editor: one page per node (`EditNodePage`), pushed by
    node id. Leaves outside "and" nodes are edited as timers by path; inside, as options
    by label. Name fields keep what is typed in local state and call the store once,
    when the edit ends (Return, focus lost, row gone); color wells go through
    `StoredColorPicker`, which hands the color over when picking pauses. Don't wire a
    field or a picker straight to a store call: each call saves the whole document.
    The add fields hold their own text too (`AddField`): text kept as `@State` of
    `EditNodePage` rebuilds the page and every row per keystroke, which lags on the phone.
    Nothing uses `LazyVGrid`: the lazy grid lost its cells when its contents
    were swapped or the app was reopened.
  - The Change Timer picker in History's details popup (`TimerPickerView`) is the Home
    grid: the same `PagedGrid`, a `BrowseTrail` of its own, and the same buttons. What
    a grid shows after some picks is `store.browseItems(at:)` and each button is a
    `BrowseCell`; both screens use them, so a change to how the grid looks or what it
    lists is made once. The picker ends a pick-through with
    `store.makeTimer(forLeaves:)` (the combination's timer, without starting it) where
    Home calls `startTimer(forLeaves:)`. The popup is `.large` only: at the medium
    detent iOS insets the sheet and scales it to 96%, and the buttons stop matching
    Home's.
  - `ContentView` returns to the Home page whenever the app goes to the background, and
    `HomeView` to its first page; UI tests that leave and reopen the app land on Home.
  - `LocationTracker.shared` handles background location (`CLLocationManager`, started from
    `TimecardApp.init`, and inert under `UITEST=1`). It sits outside `TimecardStore`
    entirely: samples are appended straight to `Timecard-Locations.csv` through
    `TimecardKit/LocationLog.swift`, and its settings live in `UserDefaults`, not
    `TimecardData`.
  - `MoodView` (the page left of Home; `ContentView` pages are Mood ⟷ Home ⟷ History) is two
    halves: focus on the left (`focus-<value>`, appended to `Timecard-Focus.csv` via
    `FocusLog.shared`) and mood on the right (`mood-<value>`, `Timecard-Moods.csv` via
    `MoodLog.shared`). Both logs are throwaway temp files under `UITEST=1`. Like
    locations, they stay out of `TimecardData`. **Export…** uses
    `DataExport.writeFolder` to put all six CSVs in one shared folder. The page never displays
    past ratings, by request: only a 2-second highlight of the button just pressed, cleared
    at once when the page loses focus (`isCurrentPage`) or the app leaves `.active`.
  - `MedView` is not a pager page: `ContentView` slides it down over the pager when
    Home's header (`timer-header`) is swiped down, and a swipe up or `med-close` puts it
    away. It appends to `Timecard-Meds.csv` via `MedLog.shared` (a temp file under
    `UITEST=1`). Unlike the mood page it shows the most recent entry, by request, and
    lets that one entry be deleted or re-timed (`MedLog.removeLast` / `updateLast`,
    which rewrite the file and keep it in time order). A failed write is shown in an alert.
  - `MiscView` is the med page's opposite: swiping *up* on the header slides it up from
    the bottom, and a swipe down or `misc-close` puts it away. One button
    (`misc-record`) appends the time to `Timecard-Misc.csv` via `MiscLog.shared`; the
    most recent entry is shown and corrected the same ways. Both pages are a
    `TrackingPage` (title, the page's buttons, the latest-entry card, the way back);
    both logs are a `CorrectableLog` in the kit. A third page of this kind should reuse
    both rather than copy `MedView`. `ContentView.pulledPage` says which one is up.
  - The mood Live Activity (Lock Screen banner showing time since the last rating) is
    drawn by the `TimecardWidgets` app-extension target. `MoodActivityAttributes.swift`
    lives in `TimecardWidgets/` but is compiled into **both** targets.
    `MoodActivityController` (app) starts a new activity on each rating and on foreground
    (if the current one is >1h old), working around iOS's 8-hour cap and its
    foreground-only start rule. It is inert under `UITEST=1`.

Core model invariants (see `Models.swift` and `TimerPath.swift`):

- **Stable IDs**: a timer's `UUID` never changes. Runs (`TimeEntry`) reference `timerID`
  and also snapshot `timerName` at record time.
- **Paths are unique** (normalized, case-sensitive): `addTimer` returns the existing timer
  rather than duplicating it, `renameTimer`/`renameFolder` refuse a collision and return
  `false`, and the UI checks `timerExists(atPath:excluding:)` first. Timers also can't
  take an existing folder's path, added (`canAddTimer(named:)`) or renamed
  (`canRenameTimer(_:to:)`). Without that check, a folder's
  pre-filled `Work/` add field would create a stray `Work` timer. Restored or reloaded
  data is not deduplicated.
- **Timers are stored in an and-or tree** (`TimerTree.swift`): `TimecardData.tree` plus
  `combinations` are the source of truth, and `TimecardData.timers` (path-named, in
  display order) is derived from them and cannot be set. A leaf outside any "and" node
  is a timer with the leaf's id; under an "and" node leaves are options, and each
  complete set of picks is a `TimerCombination` with its own stable timer id, created on
  first pick. A timer's `name` is still its full path (`Work/Meetings/Standup`), built
  from the labels on the way down, skipping the labels of an "and" node's lists.
  Change the tree only through the store (`commitTree` drops combinations whose leaves
  are gone, stops a running timer that no longer exists, and keeps the running name in
  step). The path-based store calls (`addTimer(name:)`, `renameTimer`, `renameFolder`,
  `moveItems(inFolder:)`, `contents(ofFolder:)`) remain and edit the tree.
- **Color belongs to a top-level group**: the color lives in `topLevelColors`, keyed by
  the first path component. Look it up with `store.color(for:)`. The per-timer `color`
  field is legacy and is used only for migration.
- **Runs never overlap and are kept in start order**: only one timer runs at a time.
  Every new run goes in through the store's `insertEntry`; every edit is limited by
  `RunEditing` (neighbors from `neighborBounds`, then the one-minute minimum, and the
  neighbor wins when they conflict). History's handle drag uses the same `RunEditing`
  calls, so what is dragged is what is stored. What is loaded, reloaded or restored
  goes through `TimecardStore.normalized` (runs sorted; two timers on one path told
  apart as `Name (2)`). Runs that already overlap in a file are not rewritten, so
  code that reads `entries` (like `HistoryLayout.entries(_:overlapping:)`) must not
  assume they can't.
- **Sub-minute runs** (`minimumRecordedDuration` = 60s): `stopTimer` drops them.
  `startTimer` carries the short run's start time into the next run instead.
- **Storage is forward-compatible**: the JSON has a `schemaVersion`, and decoding tolerates
  missing fields. Add new fields as optional rather than writing a migration. Dates are
  encoded as seconds since the Cocoa reference date (2001-01-01 UTC).
  A change an older build could not safely ignore needs a `schemaVersion` bump: a build
  refuses a file with a newer version instead of saving over it. The version is 3
  (2 was the tree; 3 is the ordered layout with colors only on top-level nodes). An
  older file is converted in `TimecardData.init(from:)`, and the store keeps a copy of
  it (`keepCopyOfStoredData(tag:)`, `timecard-v<n>-…`) before it first saves the new
  shape. The flat `timers` list is still written but ignored when `tree` is present.
- **The file is written by hand, not by `JSONEncoder`**: `TimecardData.orderedJSON()`
  builds an `OrderedJSON` value and `encodedJSON()` serializes it, because the order
  of the members is part of the format (`schemaVersion` first; a node as `id`,
  `label`, `kind`, `createdAt`, `color` on top-level nodes only, `children` last;
  `entries` last). A new stored field must be added there *and* to the decoder, with
  a test in `JSONFormatTests`. Reading is still `JSONDecoder`. In a version 3 file a
  top-level node's `color` is its group's color and wins over `topLevelColors` for
  that name; `TimerNode.color` / `TimerDefinition.color` in memory are only leftovers
  from older files, consumed by `migrateGroupColorsIfNeeded` and then cleared.
- **A failed load is not an empty document**: when the data file can't be read (the app
  can be started in the background before the phone's first unlock, by location updates
  or a Shortcut), `TimecardStore.loadError` is set, `persist()` and the backups do
  nothing, and the UI shows `LoadFailureView`. Never write user data from a store in that
  state; `reload()` is the retry. App Intents go through `AppStore.loadedForIntent()`.
- **Save and backup failures are shown**, not swallowed: `lastSaveError` /
  `lastBackupError` drive the warning band on Home. A mood, focus, med or misc row that
  can't be written raises an alert; a location row, a line in Settings
  (`LocationTracker.lastWriteError`).
- **Copies are kept before data is replaced**, beside the data file:
  `timecard-v1-…` (schema upgrade), `timecard-before-restore-…` (Restore),
  `timecard-unreadable-…` (set aside), `timecard-replaced-…` (a file
  `FileTimecardStorage` didn't write was in the way of a save), and
  `Timecard-Backup-kept-…` (the app started empty beside a non-empty backup; see
  `AppStore.make`). The app saves when it
  *leaves* `.active`, never on the way back in: `reload()` must see the file first.

## Gotchas

- `Timecard.xcodeproj` lists its files explicitly; it does **not** use synchronized folder
  groups. A new `.swift` file in `Timecard/`, `TimecardWidgets/`, or `TimecardUITests/` must be added to
  `project.pbxproj` (file reference, group, and build phase), or it won't compile into the
  target. Files in the `TimecardKit` package are picked up automatically.
- `TimecardKit` also declares macOS 13 only so that `swift test` can run on the host. Don't
  use iOS-only APIs in the package.

## Toggl Import/

These are one-off Python scripts for migrating the user's Toggl Track history. They are not
part of the app.

- `convert.py` turns a Toggl detailed-report CSV into Timecard's CSV row shape. It maps
  Toggl project+tags to timer paths, reuses the IDs of existing timers, and resolves
  Toggl's overlapping entries.
- `make_backup.py` merges that output into a live `Timecard-Backup.json` to produce a
  restorable `Timecard-Restore.json`. It reads and writes only the flat `timers` list
  and `topLevelColors` (both still in a version 3 file), so
  its output has no `tree`: restoring it rebuilds the tree from the paths, which turns
  any "and" node back into plain folders (ids and history are kept).

The data files in that folder are the user's personal exports and are deliberately left
untracked. Don't commit them.
