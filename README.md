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
  run and leaves the app idle.
- **Colors** — each timer has its own color (pick any with the system color
  picker; new timers are auto-assigned a distinct one). The button shows it —
  solid while running, a soft tint when idle.
- **Search** — a search bar filters timers by name, so you can start the right
  one quickly even with a long list.
- **Edit** — add, rename, recolor, delete, and reorder your timers.
- **Export** — share all completed runs as a CSV via AirDrop, Messages, Mail,
  "Save to Files", etc.
- **Automatic backup & restore** — every change is auto-saved to a CSV (history)
  and a full JSON snapshot in the app's Documents folder, exposed to the Files
  app and Finder. A **Restore from Backup…** action reloads a snapshot (with a
  confirmation, since it replaces all data). See below.
- **Durable** — state is saved on every change, when the app backgrounds, and on
  a 5-minute safety-net timer while running. An in-progress timer resumes
  automatically if the app is relaunched.
- **Light & dark mode** — follows the system appearance automatically (the UI is
  built entirely from semantic system colors).

## Project layout

```
Timecard/
├── Timecard.xcodeproj         # The iOS app project (open this)
├── Timecard/                  # App target — SwiftUI UI layer
│   ├── TimecardApp.swift      #   App entry point; owns the store
│   ├── ContentView.swift      #   Home screen (header + grid + stop + toolbar)
│   ├── ActiveTimerHeader.swift#   Running timer name + live clock
│   ├── TimerButton.swift      #   One tappable timer in the grid
│   ├── StopButton.swift       #   Fixed "Stop current timer" control
│   ├── EditTimersView.swift   #   Add / rename / delete / reorder sheet
│   ├── ShareSheet.swift       #   UIActivityViewController bridge for export
│   ├── ColorExtensions.swift  #   SwiftUI Color <-> TimerColor bridge
│   ├── PreviewSupport.swift   #   Sample data for Xcode previews
│   └── Assets.xcassets        #   App icon + accent color placeholders
└── TimecardKit/               # Local Swift package — all logic, no UI
    ├── Sources/TimecardKit/
    │   ├── Models.swift       #   TimerDefinition, TimeEntry, ActiveRun, TimecardData
    │   ├── TimerColor.swift   #   Per-timer RGB color + palette (UI-agnostic)
    │   ├── TimecardStore.swift#   Business rules + persistence orchestration
    │   ├── TimecardStorage.swift  # File + in-memory persistence backends
    │   ├── CSVExporter.swift  #   CSV generation (RFC 4180 escaping)
    │   ├── BackupWriter.swift #   Auto-backup: CSV history + full JSON snapshot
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

The test suite covers the timer rules, CSV formatting/escaping, duration
formatting, and the persistence round-trip.

- **Command line (fastest):**
  ```sh
  cd TimecardKit && swift test
  ```
- **In Xcode:** select the **TimecardKit** scheme and press ⌘U.

## Export format

Each completed run is one CSV row. Columns:

| Column             | Example                       | Notes                                  |
|--------------------|-------------------------------|----------------------------------------|
| `timer_name`       | `Work`                        | RFC 4180-quoted if it contains `,"`/newline |
| `started_at`       | `2026-06-05T09:00:00-07:00`   | ISO 8601, local time with offset       |
| `stopped_at`       | `2026-06-05T11:30:00-07:00`   | ISO 8601, local time with offset       |
| `duration_seconds` | `9000`                        | whole seconds                          |

Only **completed** runs are exported — a timer that is still running has no stop
time. Stop (or switch) the timer before exporting to include the latest run.

## Automatic backups

So you never rely on remembering to export, the app auto-backs-up after **every
change** (and on launch) to two files in its Documents folder:

- **`Timecard-Backup.csv`** — the run history, one row per completed run, in the
  same spreadsheet-friendly format as Export. Does not include colors/ordering.
- **`Timecard-Backup.json`** — a full, **restorable** snapshot of the complete
  setup: every timer's name, color, and order, plus the run history and the
  active run. Dropping this back in as `timecard.json` recreates the exact state.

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
(On My iPhone, iCloud Drive, etc.).

**Caveat:** these backups live in the app's own storage, so they survive
re-signing and app updates but **not deleting the app**. For true off-device
safety, periodically copy a backup to iCloud Drive / your Mac. (A future version
could sync to iCloud automatically — that needs a paid developer account for the
iCloud entitlement, which is why it isn't the default.)

## Design notes & extensibility

- **One source of truth.** `TimecardStore` owns all state and the rules for
  mutating it; views are thin and just call into it.
- **Stable identities.** Runs reference a timer's `id`, not its name, so renaming
  or deleting a timer never corrupts history. Each run also snapshots the name it
  was logged under.
- **Forward-compatible storage.** The on-disk JSON carries a `schemaVersion`, and
  decoding tolerates missing fields — so older/newer files still load. New
  optional fields (timer colors, categories, notes, tags…) can be added without a
  migration.
- **Pluggable persistence.** `TimecardStorage` is a protocol; the app uses a
  JSON file in Documents, tests use an in-memory backend, and iCloud/a database
  could be dropped in later.
- **Battery-friendly saving.** Because a run's start time is persisted the moment
  it begins, durability is effectively immediate. The 5-minute autosave and the
  save-on-background are cheap safety nets (one small JSON write), not a busy
  loop.
- **Testable timing.** The store takes an injectable clock, so every timing rule
  is verified deterministically.
