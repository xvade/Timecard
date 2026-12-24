# Timecard

A simple, single-tasking time tracker for iOS. One timer runs at a time; tap a
timer to switch to it, and export your history as CSV to your laptop.

## Features

- **Live header** — the running timer's name and elapsed time (`HH:MM:SS`),
  updating every second, pinned to the top of the screen in a band tinted with
  the running timer's color.
- **Timer buttons** — a grid of timers you define. Tapping one stops whatever
  was running (recording that run) and starts the tapped timer. Tapping the
  timer that's already running **restarts** it (records the current run and
  begins a fresh one).
- **Fixed Stop button** — always present, not user-editable; ends the current
  run and leaves the app idle. A run that finishes under a minute is treated as
  an accidental tap and dropped rather than recorded.
- **History** — swipe left from Home for a Calendar-style timeline of past runs
  (swipe right to return). Each day is a full 24-hour grid; runs are colored
  blocks sized to their real duration so they tile without overlapping (only one
  timer runs at a time), each labeled with the timer's name when it's tall
  enough — with the run's length (e.g. `2h`, `30m`) shown in the block's
  upper-right corner whenever that name is — and the in-progress run shows live.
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
  and you drag the start/end handles (with live time labels) to correct the run's
  times. A handle won't cross into an adjacent run — it clamps to that neighbor's
  edge, as if the timer had been switched at that moment. Tap the block again for
  a details popup to **delete** it or **change its timer** (by browsing the same
  folder UI as the home screen). Tap the dimmed area to finish.
- **Add a run by tapping a gap** — tapping blank space between two runs creates a
  run filling that gap (assigned to the previous run's timer) and drops you into
  edit mode to adjust it. Tapping the open-ended past (before the first run) or
  the future does nothing.
- **Folders** — organize timers into folders and subfolders. The home screen is
  a drill-down browser (tap a folder to open it; a breadcrumb walks back out),
  while the running-timer header and Stop button stay pinned. Folders are
  expressed in the name as a path (`Work/Meetings/Standup`): the timer **displays
  as its leaf** ("Standup") but is **stored as the full path**. Browsing always
  returns to the root on the next pickup after the app is backgrounded or the
  phone is locked.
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
- **Search** — a global search bar matches the full path (folder or leaf), so you
  can start any timer quickly from anywhere, with its folder shown for context.
- **Edit** — scoped to the folder you're browsing: it lists that folder's
  immediate children and lets you **reorder them**, with **folders as first-class
  draggable items** — a folder sits wherever you drag it among the timers, rather
  than always leading the list or trailing its earliest run. You can also add,
  rename, recolor, delete, and re-folder timers (rename a folder to re-path
  everything inside it). To reorder a subfolder's own contents, open it on the
  home screen and tap Edit there.
- **Export** — share all completed runs as a CSV, or the complete state (timers,
  colors, order, runs, the running timer) as JSON, via AirDrop, Messages, Mail,
  "Save to Files", etc.
- **Automatic backup & restore** — every change is auto-saved to a CSV (history)
  and a full JSON snapshot in the app's Documents folder, exposed to the Files
  app and Finder, plus a dated copy of the snapshot per day for the last 30
  days. A **Restore from Backup…** action reloads a snapshot (with a
  confirmation, since it replaces all data). See below.
- **Durable** — state is saved on every change, when the app backgrounds, and on
  a 5-minute safety-net timer while running. An in-progress timer resumes
  automatically if the app is relaunched.
- **Never saves over data it couldn't read** — if the data file can't be read at
  launch (the phone hasn't been unlocked since it restarted, the file is
  damaged, or it comes from a newer version), the app shows that instead of
  opening empty, saves nothing, and retries by itself when it becomes active or
  the phone is unlocked. A save or backup that fails is shown on the Home screen
  with a Retry.
- **Light & dark mode** — follows the system appearance automatically (the UI is
  built entirely from semantic system colors).

## Project layout

```
Timecard/
├── Timecard.xcodeproj         # The iOS app project (open this)
├── Timecard/                  # App target — SwiftUI UI layer
│   ├── TimecardApp.swift      #   App entry point; owns the store
│   ├── ContentView.swift      #   Paged root (Home ⟷ History) + HomeView
│   ├── HistoryView.swift      #   Calendar-style day-timeline history screen
│   ├── ActiveTimerHeader.swift#   Running timer name + live clock
│   ├── TimerButton.swift      #   One tappable timer in the grid
│   ├── StopButton.swift       #   Fixed "Stop current timer" control
│   ├── EditTimersView.swift   #   Folder-scoped add / reorder / rename sheet
│   ├── AdaptiveGrid.swift     #   Eager equal-column grid for the timer buttons
│   ├── RestoreFromBackup.swift#   Pick → confirm → replace-all restore flow
│   ├── LoadFailureView.swift  #   Shown while the data file can't be read
│   ├── ShareSheet.swift       #   UIActivityViewController bridge for export
│   ├── ColorExtensions.swift  #   SwiftUI Color <-> TimerColor bridge
│   ├── PreviewSupport.swift   #   Sample data for Xcode previews
│   └── Assets.xcassets        #   App icon + accent color placeholders
└── TimecardKit/               # Local Swift package — all logic, no UI
    ├── Sources/TimecardKit/
    │   ├── Models.swift       #   TimerDefinition, TimeEntry, ActiveRun, TimecardData
    │   ├── TimerPath.swift    #   Folder-path parsing + FolderContents (UI-agnostic)
    │   ├── TimerColor.swift   #   Per-timer RGB color + palette (UI-agnostic)
    │   ├── HistoryLayout.swift#   Arranges runs on the timeline (per-day DayEvent + whole-run TimelineRun)
    │   ├── TimecardStore.swift#   Business rules + persistence orchestration
    │   ├── TimecardStorage.swift  # File + in-memory persistence backends
    │   ├── CSVExporter.swift  #   CSV generation (RFC 4180 escaping)
    │   ├── BackupWriter.swift #   Auto-backup: CSV history + JSON snapshot + dated daily copies
    │   └── DurationFormatter.swift# HH:MM:SS formatting
    └── Tests/TimecardKitTests/#   Unit tests for all of the above
```

The logic lives in **`TimecardKit`**, separate from the SwiftUI views, so it can
be unit-tested in isolation and reused later (e.g. by a widget or watch app).

## Build & run

1. Open `Timecard.xcodeproj` in Xcode (26.x or newer).
2. Select the **Timecard** scheme and an iOS 17+ simulator or your device.
3. To run on a physical device, set your signing team under
   *Signing & Capabilities* (the project uses automatic signing; no team is
   committed).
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

**Share JSON…** sends the complete state as one JSON document — every timer
with its color and position, every completed run, and the timer that is running.
It is the same document as the automatic `Timecard-Backup.json` (see below), so
**Restore from Backup…** reads it back, and nothing is left out of it.

**Share CSV…** sends the run history only, for a spreadsheet. Each completed run
is one CSV row. Columns:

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
still running has no stop time. Stop (or switch) the timer before exporting to
include the latest run.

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
  **Timecard**, and drag the files out. (Or AirDrop the CSV via the Export button.)
- The folder is also included in encrypted Finder/iTunes and iCloud device
  backups.

Backups are refreshed after every change and on launch, and are never overwritten
with an empty file. You can also force them from the toolbar menu (top right) →
**Back Up Now** — handy before deleting the app or handing off the phone.

**To restore** the full setup (e.g. on a fresh install): toolbar menu (top right)
→ **Restore from Backup…**, pick a `Timecard-Backup.json`, and confirm. Restore
**replaces all current data** with the backup's, so it asks for explicit
confirmation first (it shows how many timers/runs are being swapped) and can't be
undone. You can restore from a backup stored anywhere the Files app can reach
(On My iPhone, iCloud Drive, etc.), including the dated copies in `Backups`.
A timer that was running when the backup was made carries on from when it
started, however long ago, and the confirmation names it. A file with nothing in
it, or one saved by a newer version of the app, is refused.

Use Restore rather than copying a file over `timecard.json` by hand: the app
only reads that file at launch, so a copy dropped in while the app is still in
memory is overwritten by its next save.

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
- **Folders are derived, not stored.** A timer's `name` is its full path
  (`Work/Meetings/Standup`); folders are computed from those paths
  (`TimerPath` / `FolderContents`). This needs no migration — every pre-folders
  name (no `/`) is simply a root timer — and keeps the model tiny. Trade-off:
  there are no empty folders, and renaming a folder re-paths its timers (one
  `renameFolder` call, ids preserved). Display order — including each folder's
  position among its siblings — is just the order of the underlying timer list,
  so it stays a single source of truth: `moveItems(inFolder:)` reorders a folder's
  children by permuting only the array slots its timers occupy (a subfolder moves
  as a whole block), which leaves other folders untouched and needs no contiguity
  assumption.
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
  and silently stripped of whatever that version added.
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
