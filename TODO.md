# TODO

Order of work: bug fixes, then things to change, then features to add.

## To try on the phone (nothing here could be checked in the simulator VM)

- [ ] the first launch of the new build converts the data file: the timers and History should look the same, and a `timecard-v1-<date>-<time>.json` copy should appear in Files › On My iPhone › Timecard
- [ ] single-timer folders: do they still ever show blank on Home?
- [ ] the data-file loss: restart the phone, leave it locked for a while with location tracking on, then open Timecard. If "Couldn't Read Your Data" appears, note the error text; the data should come back by itself once the phone is unlocked
- [ ] a Shortcut run while the phone is locked after a restart says it can't read the data, instead of starting from an empty app
- [ ] Restore from Backup… through the Files picker, from Home and from the "Couldn't Read Your Data" screen
- [ ] Home on the real screen: three columns, the bottom row, more / back / home
- [ ] "pick one from each": turn a folder into one in Edit and pick through it; start a combination from Shortcuts / Siri by name
- [ ] meds: swipe down on the header, record, change the time, delete; the swipe shouldn't fight the sideways page swipe
- [ ] focus and mood side by side on the real screen; the Lock Screen banner still follows mood
- [ ] Export… to a Mac or Files now holds five CSVs
- [ ] anything needing signing or an Apple ID (installing the build, Live Activities, location in the background, Siri)

## Bug fixes

Rechecked on 2026-12-24 against `main` at a0b73a6 (the 25 commits pushed that day); the
first pass had been made against the older `main`.

- [x] why did the admin event that lasts all summer come back? or maybe minmax was responsible for that?
    - Answered, no behavior changed (your decision). Ways the current app produces a months-long run:
      1. Restore resumes a timer that was running in the backup from its original start; the next timer you start records the whole span. Restoring the same file again brings it back. This is the likeliest chain: every data loss (next item) forced a restore from an older file.
      2. A tap on blank History fills the whole gap around it, however long, with the timer of the run after the gap (since a0b73a6; the run before it when nothing follows). Such a run starts exactly where the previous run ends and ends exactly where the next begins.
      3. Reopening the app re-read the data file (since ce4aab6). If an earlier save had failed, which nothing showed, the file still held the deleted run and reopening put it back. Closed now: a failed save is shown, and the re-read is skipped while one is outstanding.
    - The restore confirmation names a timer that will resume.
    - Nothing in the code is called "minmax". The nearest things are the `min`/`max` clamps on dragging a run's start or end; none of them can lengthen a run past its neighbors. Still unknown what it refers to.
- [x] why does the app lose track of the data file sometimes?
    - Cause of the loss: any failed read of `timecard.json` started the app empty, and the next save wrote that emptiness over the real file and both backups.
    - Likely trigger, from reading the code (it can't be staged in the simulator, which doesn't encrypt files): since 01879f4 background location relaunches the app after a phone restart, and since ce4aab6 a Shortcut can too, both possibly before the first unlock, when the file can't be read yet. The app then sat in memory empty; opening it saved (on leaving the background) and only then re-read the file.
    - Fixed: a failed read blocks saving and backups and is shown, with retry / restore / start empty; the read is retried on unlock and on opening; Shortcuts actions say the data can't be read instead of acting on an empty app.
    - [ ] Confirm on the phone: restart it, leave it locked for a while with location tracking on, then open Timecard. If the "Couldn't Read Your Data" screen ever appears, note the error text.
- [ ] why do folders with a single timer not display that timer sometimes? but then they start displaying it
    - Still not reproduced visually in the simulator (iOS 27.3), on the old or the new `main`.
    - Found on the new `main`: after leaving and reopening the app, the Home grid's cells are still drawn but are gone from the accessibility tree, every time. The lazy grid loses track of its cells across a reopen; on the phone the same breakage may be what shows as a blank folder, which would fit "disappears again the next time I open the app". Not confirmed.
    - Fix shipped: each folder gets its own scroll view, the grid is no longer lazy, and reopening no longer redraws anything when the data hasn't changed. A UI test reopens the app three times and checks the folder (it fails on `main`). Needs confirming on the phone.

## Things to change

- [x] export the full json (make exporting the full json an option in addition to exporting the csv, we'll move to just exporting the json eventually)
    - Done as **Export JSON…** in the Data menu, beside **Export…** (the folder of three CSVs from 6b96dc7). The JSON is the complete timecard document (timers, colors, order, runs, the running timer), the same one Restore reads.
    - [ ] Open question: moods and locations are not in it (they live in their own CSV files). They would have to move into the JSON before the CSV export can be dropped.
- [x] rearrange data. timers should be stored in an and-or tree. The root of it should be an or, in the sense that you pick "school OR admin OR ... OR misc". And nodes are useful for things like picking from a list of classes AND a list of activities one does in those classes (homework, lecture, exam, etc). When the user taps on an or node, they should see their choices, with the leftmost child presented first and rightmost last. When they tap on an and node, they should immediately enter the leftmost node associated with the and. Once they've satisfied that node, they should be displayed choices for the next leftmost node, and so on. These instructions might be unclear. Please seek clarification from me as necessary.
    - Done. The tree is what is stored (file version 2); folders are "or" nodes; a folder can be switched to "pick one from each" (an "and" node) in Edit. On Home, tapping an "and" node shows its first list at once, then the next; after the last pick the timer starts (your answer) and the grid goes back to where the node was tapped. Each combination is its own timer (your answer), made the first time it is picked.
    - Your existing data: the old file is converted the first time this build opens it. Every folder becomes a "pick one" folder and every timer keeps its id, so nothing looks different until you change a folder's kind. An untouched copy of the old file is kept next to it (`timecard-v1-<date>-<time>.json`, visible in Files › On My iPhone › Timecard).
    - To make a folder like `school` ask for class and activity: Edit › school › "When tapped" › "Pick one from each". If it is a folder of folders that hold only timers (`school/lecture/CSE 312` …), every timer is kept with its history, and the two lists are called "Choice 1" and "Choice 2" until you rename them (drag to change which is asked first).
    - Decided without asking (you were asleep), easy to change:
        - a timer made through "pick one from each" is named `school/CSE 312/lecture`: the lists' own names ("class", "activity") are not part of it
        - nothing on Home says which list you are picking from (you asked for no path indicator); the options the running timer was made of are outlined
        - an option is only part of a timer, so its button reads `choice-…` to tests and is not searchable until a combination with it has been picked once
        - History's Change Timer picker shows a "pick one from each" folder as a folder of the combinations made so far; a new combination has to be picked on Home first
        - changing a folder's kind any other way (not a folder of folders) asks first, because its timers stop being timers; changing back brings them back
        - color is still per top-level group (the review suggested a color per node)
        - folders made with the new Add Folder button can be empty and stay; a folder made by typing a path still goes away with its last timer
        - deleting a folder is now possible from Edit (swipe); it asks first unless the folder is empty
        - adding or removing one of the lists of a "pick one from each" folder makes the timers already made through it go away (a timer made of two picks can't match three lists); Edit asks first, and recorded time stays in History
        - nothing can be moved into a "pick one from each" folder by typing a path; its lists and options are added on its own pages
    - Not done: a run still names one timer id (the combination's), not the list of picks; a deleted timer's runs stay in History by name, as before.
- [x] there should be a minimum display size (regardless of zoom level, adjust the size of the hours it occupies to account for this) for the currently running timer that makes sure that it's always tappable
    - `main` already draws a running timer under a minute old as a full minute (488a5c5) and makes the running block editable (985342d). A minute is still only a sliver when zoomed out (under half a point at the smallest zoom).
    - Done: the running block is at least 44 points tall at any zoom, by extending the hours it is drawn across past "now" (2 h 45 min at the smallest zoom). Its label keeps the real elapsed time, and selected it keeps that height.
- [x] change the ui
    - [x] the header shouldn't get so much real estate, flatten the big bold last word of the current timer into its path and shrink the vertical margins to half their current size
        - the path is one line (`Work › Meetings › Standup`); the clock keeps its size (your answer)
    - [x] remove the stop current timer button
        - a timer now ends only when another starts, when its block is deleted in History ("Delete & Stop Timer"), or by the Stop Timer shortcut
    - [x] move search to the center-top of the screen, instead of the word "timecard"
    - [x] always open to the same screen (the home screen with the timers)
        - leaving the app from Mood or History also comes back on Home
    - [x] fit more buttons on the screen (make them smaller both vertically and horizontally, should be three per row)
        - rows are at least 52 points tall and share the height equally: 8 rows of timers (24 buttons) plus the bottom row on an iPhone 17
    - [x] no more scroll, no more path indicator at the top
        - [x] the bottom right corner of the screen should be "more" button (same size as the other buttons) (indicated by a 3 dots symbol)
            - next page, wrapping to the first after the last (your answer); it shows "2 / 3" under the dots and is dimmed when everything fits
        - [x] the bottom left corner should be a back button (indicated by an arrow that starts on the left, goes right, then doubles back on itself)
            - undoes the last step, a page turn or a folder opened (your answer); while searching it leaves the search
        - [x] the bottom center button should be a home button (indicated by a house symbol)
    - Decided without asking (you were asleep), easy to change:
        - with the path bar gone, nothing on Home says which folder you are in
        - the Change Timer picker in History keeps its old two-column scrolling grid
        - the "Running · tap to restart" line is gone from the smaller buttons; the running timer's button is the solid-colored one
        - Edit and the Data menu stay in the top bar, either side of the search field

## Features to add

- [x] Med tracking
    - [x] swipe down on the header to get to it, swipe up on its page to go back
        - the page slides down over Home; a handle at the bottom ("Swipe up to go back") can also be tapped
    - [x] give me 0mg, 40mg, and 50mg options
        - each tap records that dose and the time to `Timecard-Meds.csv` (columns `time`, `dose_mg`), in Files › On My iPhone › Timecard and in Export…
    - [x] show me the most recent tracked entry, let me delete it or edit its date/time
        - Delete asks first, then shows the entry before it; the date and time can't be set in the future
    - Decided without asking (you were asleep), easy to change:
        - recording a dose leaves you on the med page (it doesn't go back by itself)
        - if you move the latest entry to before an earlier dose, the file stays in time order, so that other dose becomes "most recent"
        - only the most recent entry can be changed in the app; older ones only by editing the CSV
        - no reminder, no Lock Screen banner, no Shortcut for meds
- [x] focus tracking
    - [x] in the mood tracking screen (left half), -5 to 5, give it its own file
        - focus is the left half and mood the right, same buttons; focus goes to `Timecard-Focus.csv` (columns `time`, `focus`), also in Export…
        - like mood, nothing about past focus ratings is shown, only the 2-second highlight
        - Decided without asking: focus buttons are blue / gray / orange so the halves can't be confused; the Lock Screen banner still counts from the last *mood* rating only

## From the adversarial review (Opus, 2026-12-24)

Fixed in the bug-fix pass:

- [x] a failed load was treated as an empty document, which then overwrote the real file and soon the backups
- [x] `schemaVersion` was never checked, so an older build would load a newer file and save it back stripped
- [x] Restore accepted any JSON object as a (empty) backup
- [x] save and backup failures were invisible; "Backup Saved" and Export never reported failure
- [x] the backup was only a mirror of the current state (now also dated daily copies, newest 30)
- [x] run edits backed up twice per change (and again in the three running-run edits added on `main`)
- [x] `FileTimecardStorage` had no tests; no test covered a failed load or save
- [x] README told you to recover by copying a backup over `timecard.json`, which the running app overwrites

Open, data safety:

- [ ] a missing `timecard.json` with a good backup beside it starts the app empty without a word
- [ ] Restore keeps no copy of the state it replaces (the dated copies only cover earlier days)
- [ ] deleting the last remaining run leaves it in `Timecard-Backup.csv` (the writer skips empty histories)
- [ ] a file copied over `timecard.json` while the app is in memory is overwritten by the next save

Open, wrong behavior:

- [ ] editing a timer's name renames it on every keystroke, and the field holds the full path: backspacing `Work/Email` to `Work/` turns the timer into a root timer "Work" and the row vanishes mid-edit (`main` now refuses a name another timer has, fb575bb, but not a name that is a folder; adding one is refused, bca53f8)
- [ ] typing through an existing group's name takes that group's color, and a `topLevelColors` key is left behind for each intermediate name (also skews the "distinct color" pick)
- [x] History is drawn an hour off after a daylight-saving change — already fixed on `main` (5200d17, `TimelineGeometry`)
- [ ] History jumps by a day if left open across midnight (any increase in day count is treated as days added at the top) — from reading, not run
- [ ] `now` in History is only refreshed on appear / foreground / "Now", so the running block and the red line stand still
- [ ] runs can be made to overlap: `updateEntry` checks no neighbors, and the drag clamp applies the one-minute minimum after the neighbor limit (the new `updateActiveRunStart` does the same: a running timer started under a minute after the previous run ended can be pulled back over it)
- [ ] a gap fill is assigned to a neighboring run's timer even if that timer has been deleted
- [ ] restored or reloaded data is not checked for two timers on one path (noted in the old `CLAUDE.md`)
- [ ] a mood, focus or location row that can't be written is dropped without a word (`MoodView.record`, `MoodView.recordFocus`, `LocationTracker.record`); the new med page does show a failed write
- [x] a folder's position is not stored: it sits at its earliest timer, so deleting that timer moves the folder — fixed by the and-or tree: a folder is a node with its own place among its siblings
- [ ] `entries` is documented as sorted by start, but gap fills are appended

Open, performance and upkeep:

- [ ] every change re-encodes the whole document and rebuilds the whole CSV on the main thread, per keystroke and per color-picker tick (about 84 ms per keystroke at 10,000 runs on this Mac)
- [ ] pinch zoom maps and sorts all history every frame (about 17 ms at 10,000 runs)
- [ ] `testInsideFolderOffersOneInheritedColorControl` never checks that the rows lack a color control
- [ ] dead code: `neighborBounds(now:)` ignores `now`; `exportCSV()` has no callers (`syncBrowsePathAfterRename` was removed with the path bar)

For the and-or tree (what the new model should make impossible):

- [x] nodes with a stable id, one parent, an ordered child list; renaming changes a label only (`renameNode`), moving is a separate operation
    - not done: a color per node (color stays per top-level group)
- [ ] runs reference node ids only; deleting a node that has history archives it
    - not done, on purpose: you chose "each combination is a timer", so a run keeps one `timerID`; the combination records which options it is made of
- [ ] one kit function for every run insert and edit, keeping runs sorted and rejecting overlaps
- [x] bump `schemaVersion`, and keep an untouched copy of the v1 file before converting

## Noticed while reading the repo (added by Claude, not yet prioritized)

- [x] UI-test seed depends on the time of day: `UITestSupport.seed()` pins "Overnight" to 23:30–00:30 but places the other runs relative to now, so for a few hours after midnight the seeded runs overlap
- [x] compiler warnings under Xcode 27.3: `ContentView.swift` used Combine types without importing Combine; `BackupWriter.swift` had an unused `try?` result
- [ ] README says no signing team is committed, but `project.pbxproj` has `DEVELOPMENT_TEAM` set
- [ ] dead code: `HistoryLayout.events` / `DayEvent` and `TimecardStore.moveTimers` are only used by their tests
- [ ] stale doc comment: `HistoryZoomUITests` header says there is no focal-centering assertion
