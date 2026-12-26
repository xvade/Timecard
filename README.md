# Timecard

A simple, single-tasking time tracker for iOS. One timer runs at a time; tap a
timer to switch to it, and export your history as CSV to your laptop.

## Features

- **Live header** — the running timer's full path on one line
  (`Work › Meetings › Standup`) and its elapsed time (`HH:MM:SS`), updating
  every second, in a compact band tinted with the running timer's color.
- **Timer buttons** — a grid of timers you define, three to a row. Tapping one
  stops whatever was running (recording that run) and starts the tapped timer.
  Tapping the timer that's already running **restarts** it (records the current
  run and begins a fresh one).
- **No scrolling, no stop button** — the grid fills the screen below the header
  and never scrolls. Its bottom row is always three buttons the same size as
  the rest: **back** (bottom left, an arrow that doubles back) undoes the last
  step, **home** (center) returns to the first page of the top level, and
  **more** (bottom right, three dots) shows the next page when a folder holds
  more than fits (24 per page on an iPhone 17), wrapping to the first page after
  the last and showing which page you are on. There is no Stop button: a timer
  runs until you start another. (To end one without starting another, delete
  the running block in History, or use the **Stop Timer** shortcut.) A run
  under a minute is treated as an accidental tap: switching to another timer
  carries its time over (the new run inherits its start), and stopping it by
  shortcut drops it.
- **Always opens to Home** — whichever page (Mood, Home, History) and folder
  were showing when you left, the app comes back on the first page of Home.
- **History** — swipe left from Home for a Calendar-style timeline of past runs
  (swipe right to return). Each day is a full-day grid (25 hours on the day DST ends, with 1 AM shown twice, and 23 when it starts); runs are colored
  blocks sized to their real duration so they tile without overlapping (only one
  timer runs at a time), each labeled with the timer's name when it's tall
  enough — with the run's length (e.g. `2h`, `30m`) shown in the block's
  upper-right corner whenever that name is — and the in-progress run shows live.
  The running block is drawn at its real length too, ending at the "now" line
  (one that is under a minute old is drawn as a minute, so it shows at all).
  Zoomed out it can be a sliver: to pick it up, tap the empty space below the
  "now" line (see *Edit the running timer*).
  A run that crosses midnight stays a **single block**, with the day boundary
  drawn as a line through it (not split into one block per day). It opens
  scrolled to "now." A
  header bar always shows the day at the top, day boundaries are marked inline,
  and scrolling up loads earlier days. **Pinch to zoom** the hour density: the
  timeline re-lays out live and stays centered on the point under your fingers
  (backed by a `UIScrollView` so the scroll offset is driven directly each
  frame), and as runs grow they reveal their name / shrink it away. You can zoom
  in far enough to comfortably select and edit even ~1-minute runs.
- **Edit a run** — tap a recorded block to enter edit mode: everything else dims,
  the selected block is labeled with its full path (`Work/Email`, not `Email`),
  and you drag the start/end handles (with live time labels) to correct the run's
  times. A handle won't cross into an adjacent run — it clamps to that neighbor's
  edge, as if the timer had been switched at that moment — and won't make the
  run shorter than a minute, unless the neighbors leave less room than that.
  Tap the block again for
  a details popup to **delete** it or **change its timer**. The popup is the
  Home grid again: three columns of the same buttons, nothing that scrolls, and
  **back / home / more** in the bottom row; folders and "pick one from each"
  nodes are gone through as on Home, and the run's current timer is the solid
  button. Picking a timer gives it the run and closes the popup. The popup
  opens at full height (at half height iOS draws a sheet inset and scaled
  down, so the buttons could not match Home's). The timeline still scrolls while you're editing
  (a handle drag suspends scrolling just for its duration); tap the dimmed area to
  finish.
- **Edit the running timer** — the in-progress run is editable too. Tap its
  block, or **tap anywhere below the "now" line**: that empty space belongs to
  the running timer, however small its block is at the current zoom. (There is
  always some blank room below the line, even at the end of the day. With no
  timer running, a tap there does nothing.) Only its
  **start** is draggable (its end is always "now"), and its details popup can
  reassign it to another timer or **delete it — which stops the timer** and
  discards the run.
- **Add a run by tapping a gap** — tapping blank space between two runs creates a
  run filling that gap (assigned to the next run's timer, the running timer if
  that comes next, or the previous run's when nothing follows or the next run's
  timer has since been deleted) and drops you into edit mode to adjust it. Tapping the open-ended past (before the first run)
  does nothing. The future is never filled either: a tap below the "now" line
  opens the running timer, or does nothing when no timer is running.
- **Folders** — organize timers into folders and subfolders. The home screen is
  a drill-down browser (tap a folder to open it; **back** walks out one step at
  a time and **home** goes straight to the top). A timer's name is its path
  (`Work/Meetings/Standup`): it **displays as its leaf** ("Standup") and is
  listed everywhere else by the full path. Browsing always returns to the top on
  the next pickup after the app is backgrounded or the phone is locked.
- **Pick one from each** — a folder can instead ask for one pick from *each* of
  several lists, in order: a class, then what you are doing for it. Tap `School`
  and the classes appear at once; pick one and the activities appear; pick one
  of those and the timer `School/CSE 312/lecture` starts, with the grid back
  where you tapped `School`. Nothing starts until the last pick, and **back**
  undoes one pick. Each combination is its own timer, made the first time you
  pick it, with its own id and history; from then on search, History, Shortcuts
  and the CSV see it like any other timer. On the way through again, the
  options the running timer was made of are marked.
- **Stable IDs** — every timer has a unique id that's preserved across renames
  and folder moves, and that id is included in the CSV export so runs of the same
  timer can be grouped even if its name/path changed over time.
- **Colors** — color belongs to each **top-level folder** and to **root timers**
  (those in no folder); every timer **inherits its top-level folder's color**, so
  a whole folder reads as one color at a glance. Pick any with the system color
  picker (a new group is auto-assigned a distinct one). Edit a top-level folder's
  or root timer's color on the root Edit screen, or change a folder's color from
  inside it; the buttons, header band, and history blocks all show it — solid
  while running, a soft tint when idle.
- **Search** — the search field in the middle of the top bar matches the full
  path (folder or leaf), so you can start any timer quickly from anywhere, with
  its folder shown for context. Results use the same paged grid; **back** leaves
  the search.
- **Edit** — opens on what you're browsing (the top level, a folder, or the
  list a "pick one from each" folder has got to) and lists what is in it, in
  the order Home shows it. **Reorder** by dragging (folders are first-class
  draggable items), **swipe to delete**, rename in place, and **tap a folder to
  open its own page**, where its name, its color and its kind are:
  - **Pick one** — an ordinary folder.
  - **Pick one from each** — its children are *lists* (add them with **Add
    List**, open one to add its options), asked top row first. The page also
    lists the timers made through it so far; swipe one to forget it. Adding
    or removing a *list* changes what a complete pick is, so the timers made
    so far stop matching and go away (their recorded time stays in History);
    the editor asks first. Adding or removing an *option* affects only the
    timers that used it.

  Changing a folder of folders (`School/lecture/CSE 312`,
  `School/homework/CSE 312`, …) to "pick one from each" keeps every timer in
  it, with its id, name and history: the subfolders become the first list and
  the timer names the second (named "Choice 1" and "Choice 2" until you rename
  them). Any other change of kind that would make timers disappear asks first;
  changing back brings them back, and recorded time is never touched.

  Outside "pick one from each" folders, timers are still named by path: add
  `Work/Meetings/Standup` and the folders are made as needed, or retype a
  timer's path to move it. A name being edited takes effect when you finish
  (Return, or leaving the field), not letter by letter. **Add Folder** makes an
  empty folder. Each full path
  is unique: adding or renaming a timer onto a path another timer already has
  (or renaming a folder so its contents would collide) is blocked with a
  message, though the same name in different folders (`Work/Standup`,
  `Personal/Standup`) is fine. A timer can't take a folder's path either,
  whether added or renamed (no `Work` timer beside a `Work` folder). A path can't lead into a "pick one
  from each" folder: its lists and options are added on its own pages.
  Deleting a folder that has anything in it asks first.
- **Mood and focus** — swipe right from Home for a page in two halves: **focus**
  on the left and **mood** on the right, each eleven buttons, 5 at the top down
  to -5. Each tap records the rating and the time, focus to `Timecard-Focus.csv`
  and mood to `Timecard-Moods.csv`. A haptic and a 2-second highlight on the
  pressed button confirm it. The highlight vanishes at once if you swipe away
  or leave the app, so the app never shows past ratings. A rating that couldn't
  be written is reported in an alert.
- **Meds** — swipe down on the header (the running timer and clock) on Home to
  pull down the med page; swipe up on it (or tap the handle at the bottom) to go
  back. Three buttons, **0 mg**, **40 mg** and **50 mg**, each record that dose
  and the time to `Timecard-Meds.csv`. Under them is the **most recent** entry:
  its dose, its date and time (tap either to change it; not into the future),
  and **Delete** (asks first). Deleting shows the entry before it. If you move
  an entry's time to before an earlier dose, that earlier-recorded dose becomes
  the most recent one. Older entries aren't shown or editable in the app.
- **Misc** — the opposite gesture: swipe **up** on the header to pull up the
  misc page; swipe down on it (or tap the handle at the top) to go back. It has
  one button, **Record**, which writes the time to `Timecard-Misc.csv`: a
  plain list of the times you pressed it, for whatever you want to count.
  Under it is the **most recent** entry, editable the same ways as a med
  entry: change its date and time (not into the future), or **Delete** it
  (asks first), which shows the entry before it.
- **Mood Lock Screen banner** — a Live Activity on the Lock Screen (and in the
  Dynamic Island) counts the time since your last mood rating. It shows only the
  elapsed time, never the rating. iOS caps a Live Activity at 8 hours (plus up
  to 4 more on screen once ended) and only lets the app start one while it's
  open, so the app starts a fresh one on every rating and whenever you open it
  (if the current one is over an hour old). Open the app or rate your mood at
  least every ~8 hours and it never disappears. Turn it off in iOS Settings ›
  Timecard › Live Activities.
- **Export** — **Export…** (top-right menu) shares a folder holding all six
  CSVs (runs, locations, moods, focus, meds, misc) via AirDrop, "Save to Files", etc. **Export
  JSON…** shares the complete timecard state (timers, colors, order, runs, the
  running timer) as one JSON file. See below.
- **Location tracking** — records your position constantly in the background
  (time, longitude, latitude) to its own CSV, included in the export.
  **Settings** (in the top-right menu) turns it on/off
  and sets how often a position is recorded, from every 15 seconds to hourly
  (default: every minute). See below.
- **Automatic backup & restore** — every change is auto-saved to a CSV (history)
  and a full JSON snapshot in the app's Documents folder, exposed to the Files
  app and Finder, plus a dated copy of the snapshot per day for the last 30
  days. A **Restore from Backup…** action reloads a snapshot (with a
  confirmation, since it replaces all data). See below.
- **Durable** — state is saved on every change, when the app backgrounds, and on
  a 5-minute safety-net timer while running. An in-progress timer resumes
  automatically if the app is relaunched.
- **Never saves over data it couldn't read** — if the data file can't be read at
  launch (the phone hasn't been unlocked since it restarted — location updates
  and Shortcuts can start the app that early — the file is damaged, or it comes
  from a newer version), the app shows that instead of
  opening empty, saves nothing, and retries by itself when it becomes active or
  the phone is unlocked. A save or backup that fails is shown on the Home screen
  with a Retry.
- **Shortcuts & Siri** — **Start Timer** (pick which one), **Stop Timer**, and
  **Current Timer** actions, available in the Shortcuts app and by voice with no
  setup (e.g. "Start Standup in Timecard", "What's running in Timecard").
  Starting a timer this way behaves exactly like tapping its button, and the app
  picks up the change when it next comes to the foreground.
- **Light & dark mode** — follows the system appearance automatically (the UI is
  built entirely from semantic system colors).

## Project layout

```
Timecard/
├── Timecard.xcodeproj         # The iOS app project (open this)
├── Timecard/                  # App target — SwiftUI UI layer
│   ├── TimecardApp.swift      #   App entry point; injects the shared store
│   ├── AppStore.swift         #   The one TimecardStore shared by UI + intents
│   ├── TimecardIntents.swift  #   App Intents for Shortcuts / Siri
│   ├── ContentView.swift      #   Paged root (Mood ⟷ Home ⟷ History) + HomeView
│   ├── HistoryView.swift      #   Calendar-style day-timeline history screen
│   ├── ActiveTimerHeader.swift#   Running timer name + live clock
│   ├── TimerButton.swift      #   One tappable timer in the grid
│   ├── PagedGrid.swift        #   Home's three-column, non-scrolling grid + back/home/more row
│   ├── EditTimersView.swift   #   The tree editor: add / reorder / rename / kind, one page per folder
│   ├── RestoreFromBackup.swift#   Pick → confirm → replace-all restore flow
│   ├── LoadFailureView.swift  #   Shown while the data file can't be read
│   ├── ShareSheet.swift       #   UIActivityViewController bridge for export
│   ├── ColorExtensions.swift  #   SwiftUI Color <-> TimerColor bridge
│   ├── PreviewSupport.swift   #   Sample data for Xcode previews
│   ├── UITestSupport.swift    #   In-memory seed data when launched with UITEST=1
│   ├── LocationTracker.swift  #   Background CLLocationManager -> location log
│   ├── SettingsView.swift     #   Location on/off + recording frequency
│   ├── MoodView.swift         #   Mood page: focus (left) and mood (right), -5…5 buttons -> their logs
│   ├── MedView.swift          #   Med page (pulled down from Home's header): doses, latest entry
│   ├── MiscView.swift         #   Misc page (pulled up from Home's header): one button, latest entry
│   ├── TrackingPage.swift     #   What the med and misc pages share: latest entry card, way back
│   ├── MoodActivityController.swift # Starts/refreshes the mood Live Activity
│   └── Assets.xcassets        #   App icon + accent color placeholders
├── TimecardWidgets/           # Widget extension: draws the mood Live Activity
│   ├── TimecardWidgetsBundle.swift # Lock Screen + Dynamic Island views
│   └── MoodActivityAttributes.swift # Shared with the app target
├── TimecardUITests/           # XCUITests for history gestures (zoom, edit, midnight runs)
├── Toggl Import/              # One-off Python scripts migrating Toggl Track history in
│                              #   (convert.py → import CSV; make_backup.py → restorable JSON)
└── TimecardKit/               # Local Swift package — all logic, no UI
    ├── Sources/TimecardKit/
    │   ├── Models.swift       #   TimerDefinition, TimeEntry, ActiveRun, TimecardData
    │   ├── TimerTree.swift    #   The and-or tree timers are stored in (nodes, picks, combinations)
    │   ├── TimerPath.swift    #   Folder-path parsing + FolderContents (UI-agnostic)
    │   ├── TimerColor.swift   #   Per-timer RGB color + palette (UI-agnostic)
    │   ├── HistoryLayout.swift#   Arranges runs on the timeline (per-day DayEvent + whole-run TimelineRun)
    │   ├── TimelineGeometry.swift # Timeline's vertical axis: real day lengths across DST
    │   ├── TimecardStore.swift#   Business rules + persistence orchestration
    │   ├── TimecardStorage.swift  # File + in-memory persistence backends
    │   ├── CSVExporter.swift  #   CSV generation (RFC 4180 escaping)
    │   ├── BackupWriter.swift #   Auto-backup: CSV history + JSON snapshot + dated daily copies
    │   ├── LocationLog.swift  #   Location CSV format, append-only log, sampling throttle
    │   ├── MoodLog.swift      #   Mood CSV format + append-only log
    │   ├── FocusLog.swift     #   Focus CSV format + append-only log
    │   ├── MedLog.swift       #   Med CSV format + log whose latest entry can be corrected
    │   ├── MiscLog.swift      #   Misc CSV format (a time per press) + the same kind of log
    │   ├── CorrectableLog.swift #  The time-ordered, correct-the-latest log both are built on
    │   ├── AppendOnlyCSVFile.swift # Shared grow-only CSV file behind both logs
    │   ├── DataExport.swift   #   Writes the export folder (runs + locations + moods)
    │   └── DurationFormatter.swift# HH:MM:SS formatting
    └── Tests/TimecardKitTests/#   Unit tests for all of the above
```

The logic lives in **`TimecardKit`**, separate from the SwiftUI views, so it can
be unit-tested in isolation and reused later (e.g. by a widget or watch app).

## Build & run

1. Open `Timecard.xcodeproj` in Xcode (26.x or newer).
2. Select the **Timecard** scheme and an iOS 17+ simulator or your device.
3. To run on a physical device, check the signing team under
   *Signing & Capabilities*. The project uses automatic signing and has the
   author's team set; anyone else building for a device picks their own there.
   (The simulator needs no team.)
4. Press **Run** (⌘R).

> The app targets **iOS 17**.

## Running the tests

**Unit tests** (`TimecardKit`) cover the timer rules, CSV formatting/escaping,
duration formatting, folder paths, the history layout, the on-disk persistence
round-trip, and what happens when a load, a save or a backup fails.

- **Command line (fastest):**
  ```sh
  cd TimecardKit && swift test
  ```
- **In Xcode:** select the **TimecardKit** scheme and press ⌘U.

**UI tests** (`TimecardUITests`) drive real gestures the simulator CLI can't —
notably history pinch-to-zoom — and assert behavior by measuring on-screen
element positions (e.g. that zoom stays centered on the pinched block). They
launch the app with `UITEST=1`, which loads deterministic in-memory data
(`UITEST_SEED` and `UITEST_STORAGE` select variants, such as storage that can't
be read; see `Timecard/UITestSupport.swift`).

```sh
xcodebuild test -scheme Timecard \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

## Export format

The toolbar menu (top right) offers two exports.

**Export JSON…** sends the complete timecard state as one JSON document: every
timer with its color and position, every completed run, and the timer that is
running. It is the same document as the automatic `Timecard-Backup.json` (see
below), so **Restore from Backup…** reads it back. It does not include the
location, mood, focus and med logs, which live in their own CSV files.

The JSON is written to be read. Its members come in a fixed order:

```json
{
  "schemaVersion": 3,
  "tree": [
    {
      "id": "659C83E6-…",
      "label": "Work",
      "kind": "or",
      "createdAt": 800000000,
      "color": { "red": 0, "green": 0.48, "blue": 1 },
      "children": [
        { "id": "57E73668-…", "label": "Email", "kind": "leaf", "createdAt": 800000000 }
      ]
    }
  ],
  "combinations": [],
  "timers": [
    { "id": "57E73668-…", "name": "Work/Email", "createdAt": 800000000 }
  ],
  "topLevelColors": { "Work": { "red": 0, "green": 0.48, "blue": 1 } },
  "entries": [
    { "id": "…", "timerID": "57E73668-…", "timerName": "Work/Email",
      "startedAt": 800000000, "stoppedAt": 800001800 }
  ]
}
```

(Shown compactly; the file puts each member on its own line.)

- **`schemaVersion`** is always first, so a reader knows which format follows.
- **`tree`** is the timers as they are arranged: each node is `id`, `label`,
  `kind` (`leaf`, `or` for a folder, `and` for "pick one from each"),
  `createdAt`, and last its `children`. Only a **top-level** node has a
  `color`: it is the color of everything under it.
- **`combinations`** are the timers made by picking through an "and" node
  (`id`, the `leaves` picked, `createdAt`).
- **`timers`** is the same set as a flat list of full paths, for tools that
  don't know the tree. It is derived: the app ignores it when there is a
  `tree`. A `color` appears only on a timer at the top level.
- **`topLevelColors`** lists the group colors by name. It repeats the colors of
  the top-level nodes and also keeps the colors of names no longer in the tree,
  so old runs in History keep theirs. If you edit a color by hand, edit the
  top-level node's: for a name that is in the tree, that one wins.
- **`activeRun`** is there only while a timer is running; **`entries`**, the
  completed runs, come last because they are the long part.

Dates are seconds since 2001-01-01 UTC.

**Export…** writes a folder named `Timecard-Export-<date>-<time>` containing:

- **`Timecard-Runs.csv`**: completed runs (below).
- **`Timecard-Locations.csv`**: the location log (see *Location tracking*).
- **`Timecard-Moods.csv`**: the mood log, with columns `time` (ISO 8601, local
  time with offset) and `mood` (-5 to 5).
- **`Timecard-Focus.csv`**: the focus log, with columns `time` and `focus`
  (-5 to 5).
- **`Timecard-Meds.csv`**: the med log, with columns `time` and `dose_mg`
  (0, 40 or 50), in time order.
- **`Timecard-Misc.csv`**: the misc log, one column, `time`: when the misc
  page's button was pressed, in time order.

All six files are always included, even if one is still empty (header row
only). It's shared as a folder, so use a destination that accepts folders, such
as AirDrop to a Mac or Save to Files.

Each completed run is one row of `Timecard-Runs.csv`. Columns:

| Column             | Example                       | Notes                                  |
|--------------------|-------------------------------|----------------------------------------|
| `timer_id`         | `939C927E-…-9403B9490279`     | stable UUID; unchanged across renames/moves |
| `timer_name`       | `Work/Meetings/Standup`       | full folder path; RFC 4180-quoted if it contains `,"`/newline |
| `started_at`       | `2026-06-05T09:00:00-07:00`   | ISO 8601, local time with offset       |
| `stopped_at`       | `2026-06-05T11:30:00-07:00`   | ISO 8601, local time with offset       |
| `duration_seconds` | `9000`                        | whole seconds                          |

Use `timer_id` as the key when analyzing on your laptop: it stays constant even
if a timer is renamed or moved between folders, while `timer_name` is the path at
the moment each run was recorded. Only **completed** runs are exported — a timer
still running has no stop time. Switch timers before exporting to include the
latest run.

## Location tracking

Location is tracked continuously in the background (the `location` background
mode, never auto-paused), and one position is kept per **recording interval** set
in Settings. Each kept position is appended to **`Timecard-Locations.csv`** in the
app's Documents folder, which is both the storage and what **Export…** copies.
Columns:

| Column      | Example                     | Notes                              |
|-------------|-----------------------------|------------------------------------|
| `time`      | `2026-06-05T09:00:00-07:00` | ISO 8601, local time with offset   |
| `longitude` | `-122.301234`               | decimal degrees, 6 places (~0.1 m) |
| `latitude`  | `47.654321`                 | decimal degrees, 6 places (~0.1 m) |

- **Permission:** the app asks on first launch. With **Always**, tracking also
  resumes on its own if iOS terminates the app (significant-change monitoring
  relaunches it). With **While Using**, it keeps recording in the background,
  with a blue status-bar indicator, but stops if the app is closed.
- **Battery:** GPS stays on the whole time, whatever the interval, so expect a
  noticeable battery cost. The interval controls how much is *recorded*, not how
  often the hardware wakes up.
- **Not in the JSON backup:** location history lives only in its CSV, so
  **Restore from Backup…** neither restores nor clears it.

## Automatic backups

So you never rely on remembering to export, the app auto-backs-up after **every
change** (and on launch) in its Documents folder:

- **`Timecard-Backup.csv`** — the run history, one row per completed run, in the
  same spreadsheet-friendly format as Export. Does not include colors/ordering.
- **`Timecard-Backup.json`** — a full, **restorable** snapshot of the complete
  setup: every timer's name, color, and order, plus the run history and the
  active run. It mirrors the current state, so it is overwritten by every change.
- **`Backups/Timecard-YYYY-MM-DD.json`** — a dated copy of that snapshot for each
  day you used the app. Today's copy follows your changes; earlier days' copies
  are left alone, so each holds that day's final state. The newest 30 are kept.
  These are what let you go back after a mistake (a wrong delete, restoring the
  wrong file), which the mirror alone can't, since the mistake reaches it at once.

That folder is exposed (`UIFileSharingEnabled` + `LSSupportsOpeningDocumentsInPlace`),
so you can reach both backups — and the live `timecard.json` — without Xcode:

- **On the phone:** Files app → Browse → On My iPhone → **Timecard**.
- **From a Mac:** connect the phone, open Finder → the device → **Files** tab →
  **Timecard**, and drag the files out. (Or AirDrop them via the Export button.)
- The folder is also included in encrypted Finder/iTunes and iCloud device
  backups.

Backups are refreshed after every change and on launch, and are never overwritten
with an empty file. (One exception: when you delete the last run in the app, the
CSV goes down to its header row too, so it doesn't keep a run you removed.) You can also force them from the toolbar menu (top right) →
**Back Up Now** — handy before deleting the app or handing off the phone.

**To restore** the full setup (e.g. on a fresh install): toolbar menu (top right)
→ **Restore from Backup…**, pick a `Timecard-Backup.json`, and confirm. Restore
**replaces all current data** with the backup's, so it asks for explicit
confirmation first (it shows how many timers/runs are being swapped). What it
replaces is kept as `timecard-before-restore-<date>-<time>.json` in the same
folder; restoring that file undoes the restore. You can restore from a backup stored anywhere the Files app can reach
(On My iPhone, iCloud Drive, etc.), including the dated copies in `Backups`.
A timer that was running when the backup was made carries on from when it
started, however long ago, and the confirmation names it. A file with nothing in
it, or one saved by a newer version of the app, is refused.

Use Restore rather than copying a file over `timecard.json` by hand. The app
re-reads that file when it comes to the foreground, so a copy dropped in while
the app is in the background is picked up, without the confirmation or the
kept copy that Restore gives. If the app saves first (it does on every change,
and every five minutes while a timer runs), the file it finds in the way is
kept as `timecard-replaced-<date>-<time>.json` rather than lost.

**If the data file is missing** but the automatic backup is not (the app has no
timers and no runs, and `Timecard-Backup.json` or a dated copy holds some), Home
says that a backup was found, what it holds and from when, and offers
**Restore This Backup**. Nothing is restored unless you tap it. Because the
first thing you add would otherwise overwrite that backup, the app first sets a
copy of it aside as `Timecard-Backup-kept-<date>-<time>.json`.

**If the data file can't be read**, the app says so instead of opening empty,
and shows the underlying error. Nothing is saved while it is in that state, so
the file is left exactly as it was. It retries whenever it becomes active or the
phone is unlocked; you can also restore a backup or start empty from that
screen, and either one keeps the unreadable file, renamed
`timecard-unreadable-<date>.json`, next to the others.

**Caveat:** these backups live in the app's own storage, so they survive
re-signing and app updates but **not deleting the app**. For true off-device
safety, periodically copy a backup to iCloud Drive / your Mac. (A future version
could sync to iCloud automatically — that needs a paid developer account for the
iCloud entitlement, which is why it isn't the default.)

## Design notes & extensibility

- **One source of truth.** `TimecardStore` owns all state and the rules for
  mutating it; views are thin and just call into it.
- **Stable identities.** Every timer has a `UUID` `id` that never changes — not
  on rename, not when moved between folders. Runs reference that `id` (and also
  snapshot the path they were logged under), so history is never corrupted and
  the CSV's `timer_id` column lets you group a timer's runs across renames.
- **Timers are stored in an and-or tree** (`TimerTree`, `TimerNode`). A leaf is
  something to pick; an "or" node (a folder) is a list to pick one child from;
  an "and" node needs a pick from each child in turn. The top of the tree is an
  implicit "or". Children are ordered, and that order is the display order,
  leftmost first. Every node has a stable `id`; renaming changes a label and
  nothing else.
  - Outside "and" nodes a leaf *is* a timer and its id is the timer's id.
  - Under an "and" node the leaves are options. A complete set of picks is a
    `TimerCombination` — the timer's id plus the leaves picked — created the
    first time it is chosen. Its name comes from the tree (the labels on the
    way down, without the labels of the lists themselves), so renaming an option
    or reordering the lists renames the timer without touching its id or runs.
  - The flat list of path-named timers (`store.timers`) is *derived* from the
    tree, and is what History, search, Shortcuts and the CSV use. It is also
    still written to the JSON (as `timers`), ignored on load, so the file can be
    read without knowing about the tree.
  - `TimerTree.walk(_:)` is the one place that knows how picks lead through the
    tree; Home only keeps the list of node ids tapped (`BrowseTrail`).
  - The store's path-based calls (`addTimer(name:)`, `renameTimer`,
    `renameFolder`, `moveItems(inFolder:)`, `contents(ofFolder:)`) still work and
    edit the tree: a folder made by a path disappears with its last timer, one
    made with **Add Folder** stays.
- **Color is a top-level-group property.** Rather than a color per timer, the
  document keeps a small `topLevelColors` map keyed by each timer's first path
  component — a top-level folder (`Work`) or a root timer (`Lunch`). A timer's
  displayed color is looked up from that map (`store.color(for:)`), so all timers
  in a folder share one color and nested subfolders don't carry their own. The
  store keeps the map populated as you add/rename/move (carrying a folder's color
  across a rename), and files saved before this change are migrated on load by
  seeding each group from its first member's old per-timer color.
- **Forward-compatible storage.** The on-disk JSON carries a `schemaVersion`, and
  within a version decoding tolerates missing and unknown fields — so new
  optional fields (timer colors, categories, notes, tags…) can be added without a
  migration. A file with a *higher* schema version is refused rather than loaded
  and silently stripped of whatever that version added. The version is now 3.
  Version 2 brought the and-or tree; version 3 is the readable layout described
  under *Export format* (the version first, members in a fixed order, a color
  only on top-level nodes — earlier files carried a leftover color on every
  node and timer, which nothing used once groups had their colors). A version 1
  file — timers as a flat list of paths — is converted when it is first
  opened: every folder becomes an "or" node and every timer keeps its id, so
  nothing changes on screen. Before the first save in a new version an untouched
  copy of the old file is kept beside it as `timecard-v1-<date>-<time>.json`
  (or `timecard-v2-…`). Going back to a build from before the tree
  loses nothing recorded, but that build knows only the flat list: it refuses
  the file if it has the newer-version check, or else rewrites it without the
  tree, turning "pick one from each" folders back into plain ones.
- **A failed load is not an empty document.** `TimecardStore.loadError` marks a
  store whose data couldn't be read; while it is set, `persist()` and the backups
  do nothing, so the file on disk can't be replaced by the empty placeholder in
  memory. Leaving that state by restoring or starting empty first moves the
  unreadable file aside (`TimecardStorage.setAsideStoredData()`).
- **Pluggable persistence.** `TimecardStorage` is a protocol; the app uses a
  JSON file in Documents, tests use an in-memory backend, and iCloud/a database
  could be dropped in later.
- **Battery-friendly saving.** Because a run's start time is persisted the moment
  it begins, durability is effectively immediate. The 5-minute autosave and the
  save-on-background are cheap safety nets (one small JSON write), not a busy
  loop.
- **Testable timing.** The store takes an injectable clock, so every timing rule
  is verified deterministically.
