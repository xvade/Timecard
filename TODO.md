# TODO

Order of work: bug fixes, then things to change, then features to add.

## Bug fixes

- [x] why did the admin event that lasts all summer come back? or maybe minmax was responsible for that?
    - Answered, no behavior changed (your decision). Two confirmed ways to get a months-long run, both left as they are:
      a tap on blank History fills the whole gap around it with the previous run's timer, however long the gap;
      and Restore resumes a timer that was running in the backup from its original start, so the next switch records the whole span.
      Either one recreates the run after it is deleted (another stray tap; another restore of the same file).
      A gap fill can be told apart: it starts exactly where the previous run ends and ends exactly where the next begins.
    - The restore confirmation now names a timer that will resume, and restores should be rarer now that the data file is no longer lost (next item).
    - Nothing in the code is called "minmax"; still unknown what that refers to.
- [x] why does the app lose track of the data file sometimes?
    - Cause of the loss: any failed read of `timecard.json` at launch started the app empty, and the next save wrote that emptiness over the real file. Fixed: a failed read now blocks saving and is shown, with retry / restore / start empty.
    - [ ] Still unknown: what makes the read fail on the phone (suspected: launched before the first unlock after a restart). If the "Couldn't Read Your Data" screen ever appears, note the error text it shows.
- [ ] why do folders with a single timer not display that timer sometimes? but then they start displaying it
    - Not reproduced in the simulator (iOS 27.3). Shipped a structural fix: each folder gets its own scroll view, and the grid is no longer lazy. Needs confirming on the phone; if it still happens, note whether a timer was running and whether the root had been scrolled.

## Things to change

- [ ] export the full json (make exporting the full json an option in addition to exporting the csv, we'll move to just exporting the json eventually)
- [ ] rearrange data. timers should be stored in an and-or tree. The root of it should be an or, in the sense that you pick "school OR admin OR ... OR misc". And nodes are useful for things like picking from a list of classes AND a list of activities one does in those classes (homework, lecture, exam, etc). When the user taps on an or node, they should see their choices, with the leftmost child presented first and rightmost last. When they tap on an and node, they should immediately enter the leftmost node associated with the and. Once they've satisfied that node, they should be displayed choices for the next leftmost node, and so on. These instructions might be unclear. Please seek clarification from me as necessary.
- [ ] there should be a minimum display size (regardless of zoom level, adjust the size of the hours it occupies to account for this) for the currently running timer that makes sure that it's always tappable
- [ ] change the ui
    - [ ] the header shouldn't get so much real estate, flatten the big bold last word of the current timer into its path and shrink the vertical margins to half their current size
    - [ ] remove the stop current timer button
    - [ ] move search to the center-top of the screen, instead of the word "timecard"
    - [ ] always open to the same screen (the home screen with the timers)
    - [ ] fit more buttons on the screen (make them smaller both vertically and horizontally, should be three per row)
    - [ ] no more scroll, no more path indicator at the top
        - [ ] the bottom right corner of the screen should be "more" button (same size as the other buttons) (indicated by a 3 dots symbol)
        - [ ] the bottom left corner should be a back button (indicated by an arrow that starts on the left, goes right, then doubles back on itself)
        - [ ] the bottom center button should be a home button (indicated by a house symbol)

## Features to add

- [ ] Med tracking
    - [ ] swipe down on the header to get to it, swipe up on its page to go back
    - [ ] give me 0mg, 40mg, and 50mg options
    - [ ] show me the most recent tracked entry, let me delete it or edit its date/time
- [ ] focus tracking
    - [ ] in the mood tracking screen (left half), -5 to 5, give it its own file

## From the adversarial review (Opus, 2026-12-24)

Fixed in the bug-fix pass:

- [x] a failed load was treated as an empty document, which then overwrote the real file and soon the backups
- [x] `schemaVersion` was never checked, so an older build would load a newer file and save it back stripped
- [x] Restore accepted any JSON object as a (empty) backup
- [x] save and backup failures were invisible; "Backup Saved" and Export never reported failure
- [x] the backup was only a mirror of the current state (now also dated daily copies, newest 30)
- [x] run edits backed up twice per change
- [x] `FileTimecardStorage` had no tests; no test covered a failed load or save
- [x] README told you to recover by copying a backup over `timecard.json`, which the running app overwrites

Open, data safety:

- [ ] a missing `timecard.json` with a good backup beside it starts the app empty without a word
- [ ] Restore keeps no copy of the state it replaces (the dated copies only cover earlier days)
- [ ] deleting the last remaining run leaves it in `Timecard-Backup.csv` (the writer skips empty histories)
- [ ] a file copied over `timecard.json` while the app is in memory is overwritten by the next save

Open, wrong behavior:

- [ ] editing a timer's name renames it on every keystroke, and the field holds the full path: backspacing `Work/Email` to `Work/` turns the timer into a root timer "Work" and the row vanishes mid-edit
- [ ] typing through an existing group's name takes that group's color, and a `topLevelColors` key is left behind for each intermediate name (also skews the "distinct color" pick)
- [ ] History is drawn an hour off after a daylight-saving change: blocks use elapsed hours, the grid assumes 24-hour days
- [ ] History jumps by a day if left open across midnight (any increase in day count is treated as days added at the top) — from reading, not run
- [ ] `now` in History is only refreshed on appear / foreground / "Now", so the running block and the red line stand still
- [ ] runs can be made to overlap: `updateEntry` checks no neighbors, and the drag clamp applies the one-minute minimum after the neighbor limit
- [ ] a gap fill is assigned to the previous run's timer even if that timer has been deleted
- [ ] a folder's position is not stored: it sits at its earliest timer, so deleting that timer moves the folder
- [ ] `entries` is documented as sorted by start, but gap fills are appended

Open, performance and upkeep:

- [ ] every change re-encodes the whole document and rebuilds the whole CSV on the main thread, per keystroke and per color-picker tick (about 84 ms per keystroke at 10,000 runs on this Mac)
- [ ] pinch zoom maps and sorts all history every frame (about 17 ms at 10,000 runs)
- [ ] `testInsideFolderOffersOneInheritedColorControl` never checks that the rows lack a color control
- [ ] dead code: `syncBrowsePathAfterRename` can never act; `neighborBounds(now:)` ignores `now`; `exportCSV()` has no callers

For the and-or tree (what the new model should make impossible):

- [ ] nodes with a stable id, one parent, an ordered child list and their own optional color; renaming changes a label only, moving is a separate operation
- [ ] runs reference node ids only (a run through an "and" node needs a list of chosen node ids, not one `timerID`); deleting a node that has history archives it
- [ ] one kit function for every run insert and edit, keeping runs sorted and rejecting overlaps
- [ ] bump `schemaVersion`, and keep an untouched copy of the v1 file before converting

## Noticed while reading the repo (added by Claude, not yet prioritized)

- [x] UI-test seed depends on the time of day: `UITestSupport.seed()` pins "Overnight" to 23:30–00:30 but places the other runs relative to now, so for a few hours after midnight the seeded runs overlap
- [x] compiler warnings under Xcode 27.3: `ContentView.swift` used Combine types without importing Combine; `BackupWriter.swift` had an unused `try?` result
- [ ] README says no signing team is committed, but `project.pbxproj` has `DEVELOPMENT_TEAM` set
- [ ] dead code: `HistoryLayout.events` / `DayEvent` and `TimecardStore.moveTimers` are only used by their tests
- [ ] stale doc comment: `HistoryZoomUITests` header says there is no focal-centering assertion
