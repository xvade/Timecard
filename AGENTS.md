# Agent notes: Timecard

A single-tasking iOS time tracker (SwiftUI, iOS 17+, no third-party dependencies).
`README.md` describes the features and the design; `TODO.md` is the work queue.

## Where things live

- `TimecardKit/` — local Swift package with all the logic and no UI imports.
  `TimecardStore` is the single source of truth; put rules there, with unit tests in
  `TimecardKit/Tests/TimecardKitTests/`.
- `Timecard/` — the app target: thin SwiftUI views that call into the store.
  `HistoryView.swift` (a `UIScrollView` wrapper with pinch-zoom and run editing) is the
  complicated one.
- `TimecardUITests/` — XCUITests. They launch the app with `UITEST=1`, which loads
  in-memory seed data from `Timecard/UITestSupport.swift` instead of the real file.
- `Timecard.xcodeproj` — one scheme, `Timecard`. Its files are listed by hand in
  `project.pbxproj` (no synchronized folders), so a new file in `Timecard/` or
  `TimecardUITests/` needs a file reference, a build-file entry and a group entry there.
  New files in `TimecardKit/` need nothing.

## Build and test

Unit tests (the `Timecard` scheme does not run these):

```sh
cd TimecardKit && swift test
```

Build the app for the simulator:

```sh
xcodebuild build -scheme Timecard -destination 'platform=iOS Simulator,name=iPhone 17'
```

UI tests (about three minutes):

```sh
xcodebuild test -scheme Timecard -destination 'platform=iOS Simulator,name=iPhone 17'
```

One class or test: add `-only-testing:TimecardUITests/HistoryEditUITests` (optionally
`/testName`).

Screenshot of the running app with the seed data:

```sh
SIMCTL_CHILD_UITEST=1 xcrun simctl launch "iPhone 17" com.vantuyl.Timecard
xcrun simctl io "iPhone 17" screenshot <file>
```

## Conventions

- Views find elements in UI tests by accessibility identifier (`timer-<leaf>`,
  `folder-<name>`, `event-<leaf>`, `edit-…`); keep them stable or update the tests.
- The store takes an injectable clock (`now:`); tests never read the real time.
- On-disk JSON decoding is tolerant: a new field must decode when absent.
- Update `README.md` when behavior it describes changes, and tick items in `TODO.md`.
