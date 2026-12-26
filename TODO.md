# TODO

Order of work: bug fixes, then things to change, then features to add.

**Where this stands (2026-12-24):** every item that could be done in the simulator VM is done and
ticked: the bug fixes, the things to change, the features, and the review findings. Each open box
below is a check that needs the phone. Two of them repeat further down, under the bug they belong
to (the data-file loss, and the single-timer folder, whose fix has passing tests but whose cause was
never seen on screen here).

## To try on the phone (nothing here could be checked in the simulator VM)

You, 2026-12-25: the boxes still open here have not been tried yet and stay open for later; nothing more is asked of Claude on them until you report back.

- [x] the first launch of the new build converts the data file: the timers and History should look the same, and a `timecard-v1-<date>-<time>.json` copy should appear in Files › On My iPhone › Timecard
    - you, 2026-12-25: "first launch conversion seems good"
- [ ] single-timer folders: do they still ever show blank on Home?
- [ ] the data-file loss: restart the phone, leave it locked for a while with location tracking on, then open Timecard. If "Couldn't Read Your Data" appears, note the error text; the data should come back by itself once the phone is unlocked
- [ ] a Shortcut run while the phone is locked after a restart says it can't read the data, instead of starting from an empty app
- [ ] Restore from Backup… through the Files picker, from Home and from the "Couldn't Read Your Data" screen
- [x] Home on the real screen: three columns, the bottom row, more / back / home
    - you, 2026-12-25: seen working on the phone
- [ ] "pick one from each": turn a folder into one in Edit and pick through it; start a combination from Shortcuts / Siri by name
- [x] meds: swipe down on the header, record, change the time, delete; the swipe shouldn't fight the sideways page swipe
    - you, 2026-12-25: seen working on the phone
- [x] focus and mood side by side on the real screen; the Lock Screen banner still follows mood
    - you, 2026-12-25: seen working on the phone
- [x] Export… to a Mac or Files now holds five CSVs
    - you, 2026-12-25: "export looks fine"
    - since 2026-12-26 it holds six: `Timecard-Misc.csv` is the new one
- [ ] after a few days of use, look in Files › On My iPhone › Timecard: there should be no `timecard-replaced-…` files unless you copied a file in yourself. If they pile up, something on the phone rewrites the data file and I should know what
- [x] History left open over midnight: the view should stay where it was and the new day appear below
    - you, 2026-12-25: "history over midnight is good"
- [ ] rename a timer in Edit: tap a timer's name in the Edit list and change it with the phone's keyboard. The row should stay where it is, and the timer keep its old name, until you press Return or Done (it used to be renamed letter by letter)
- [ ] the first launch of the build with the new JSON layout: timers, colors and History look the same, a `timecard-v2-<date>-<time>.json` copy appears in Files, and Export JSON… starts with `"schemaVersion": 3`
- [ ] typing in the Edit page's add fields (Add Timer, Add Folder, Add List, Add Option) should no longer lag (see "Reported from the phone" below)
- [ ] History: with a timer running, tap the blank space below the red "now" line, at the usual zoom and zoomed all the way out; the running timer should open for editing. Check it doesn't get in the way (a stray tap there now dims the screen until you tap again)
- [ ] misc: swipe up on the header (there is little room above it; say if the swipe is hard to make), press Record, change the time, delete, swipe down to go back; the swipe down on the header should still open meds
- [ ] History: tap a selected run to open Change Timer. It should look and work like Home's grid (three columns, back / home / more at the bottom, no scrolling) and open at full height
- [ ] anything needing signing or an Apple ID (installing the build, Live Activities, location in the background, Siri)

## Reported from the phone

- [x] 2026-12-25, you: "typing into the list creation field is laggy"
    - Cause, measured in the simulator: the text of the add fields was state of the whole Edit page, so each keystroke rebuilt the page and every row on it, and each row then re-checked its name against every timer. Typing 30 characters on a page of 30 rows: 12 page rebuilds and 360 row rebuilds.
    - Fixed: each add field (timer, folder, list, option) keeps its own text, and a row only checks its name while it is being changed. The same 30 characters: 0 page rebuilds, 0 row rebuilds.
    - Decided without asking: the "already exists" / "is a folder" message for a new timer now shows in small red type right under the field instead of under the section.
    - I took "list creation field" to be an add field on the Edit page; all four share the fix. Needs your confirmation on the phone (listed above), since lag can't be felt in the simulator.

## Bug fixes

Rechecked on 2026-12-24 against `main` at a0b73a6 (the 25 commits pushed that day); the
first pass had been made against the older `main`.

- [x] why did the admin event that lasts all summer come back? or maybe minmax was responsible for that?
    - Answered, no behavior changed (your decision). Ways the current app produces a months-long run:
      1. Restore resumes a timer that was running in the backup from its original start; the next timer you start records the whole span. Restoring the same file again brings it back. This is the likeliest chain: every data loss (next item) forced a restore from an older file.
      2. A tap on blank History fills the whole gap around it, however long, with the timer of the run after the gap (since a0b73a6; the run before it when nothing follows). Such a run starts exactly where the previous run ends and ends exactly where the next begins.
      3. Reopening the app re-read the data file (since ce4aab6). If an earlier save had failed, which nothing showed, the file still held the deleted run and reopening put it back. Closed now: a failed save is shown, and the re-read is skipped while one is outstanding.
    - The restore confirmation names a timer that will resume.
    - Nothing in the code, in any commit message or in any past diff is called "minmax". The nearest things are the `min`/`max` clamps on dragging a run's start or end; none of them can lengthen a run past its neighbors.
        - your answer (2026-12-24): you don't remember what it referred to; dropped.
    - Found later in `Toggl Import/`, not acted on (your answer: leave the scripts): "admin" is the Toggl tag `school-admin`, so the run is a `school/admin` run and may have come in with the import. A Toggl entry left running is imported at its full length, and every restore of `Timecard-Restore.json` brings it back after it was deleted in the app. `make_backup.py` also merges the Toggl runs with the app's runs without checking that they overlap, and leaves out a running timer. Not checked against your data, which is not in this VM.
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
    - moods, focus, meds and locations are not in it (they live in their own CSV files). They would have to move into the JSON before the CSV export can be dropped.
        - your answer (2026-12-24): not now. Both exports stay as they are; the CSV folder is the only export of those four logs.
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
    - **Undone 2026-12-26 at your request**; see "undo the change where the currently running timer is always large" below.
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

- [x] change the way the json is done (asked 2026-12-25)
    - [x] add a version number for the format of the json as the first entry in the json object, so that if we change it again in the future we can know when to activate legacy import structures
        - The file already had one, `schemaVersion` (it was 2), but sorted in among the other keys. It is now the first thing in the file, and it is 3 for this format.
        - It already does the job you describe: reading a version 1 file switches on the flat-list import, a version 2 file the old color handling. A file with a later version than the build knows is refused, not guessed at.
        - Decided without asking: bumped to 3 rather than staying at 2, because the meaning of a node's `color` changes (below) and a reader has to be able to tell. The cost: a build from before this change refuses a version 3 file. Opening a version 2 file keeps an untouched copy first (`timecard-v2-<date>-<time>.json`).
    - [x] remove the color field from everything but the top level nodes (in both the tree section of the file and the list-of-timers section of the file); this should be doable without loss of functionality (flag it if it isn't)
        - Done, and nothing is lost. The per-node and per-timer colors were leftovers from before colors belonged to top-level groups: once a group has its color (always, in a file the app wrote) nothing reads them.
        - A top-level node's `color` now holds something real, the group's color; before it held a leftover too.
        - Flagged, small: (1) a color you type onto a node *below* the top level is ignored; (2) `topLevelColors` is still written, complete. It is needed for names no longer in the tree (old runs in History keep their color) and the Toggl scripts read it. For a name that is in the tree, the top-level node's color wins when the file is read. Say if you would rather have it hold only the names not in the tree.
        - A file that somehow has per-timer colors but no group colors (version 1, or one made by hand) keeps them the way the app always migrated them: the group takes its first timer's color.
    - [x] switch to listing fields in the order id, label, kind, createdAt, children. This will make the file significantly more readable
        - `JSONEncoder` can only sort keys or leave them in no order, so the file is now written by a small writer of its own (`OrderedJSON`); reading is unchanged.
        - Decided without asking: a top-level node's `color` goes between `createdAt` and `children`, so `children` stays last.
        - Decided without asking, the rest of the file: `schemaVersion`, `tree`, `combinations`, `timers`, `topLevelColors`, `activeRun`, then `entries` last (the long part). Timers are `id`, `name`, `createdAt` (, `color`); runs `id`, `timerID`, `timerName`, `startedAt`, `stoppedAt`.
        - Also: paths are written `Work/Email`, no longer `Work\/Email`, and a whole number of seconds has no `.0`.
        - Not done, say if you want it: putting short objects (a color, a run) on one line each. It would cut the file to about a fifth of its lines.
    - Writing 10,000 runs takes the same time as before (about 30 ms, release build, this Mac).
    - To try on the phone: the first launch rewrites the data file as version 3 and leaves a `timecard-v2-…` copy; Export JSON… gives the new layout.

- [x] undo the change where the currently running timer is always large; instead, tapping beneath the now bar puts you into edit mode for the currently running timer (asked 2026-12-26)
    - [x] the running block is drawn at its real length again, at every zoom; selected, it is its real length too
        - Taken out: the 44-point minimum, the drawing past "now", and what came with it (the label that gave the real time while the block was drawn longer).
        - Kept, because it was in the app before that change (488a5c5) and you didn't ask for it to go: a timer under a minute old is drawn as one minute, so it shows at all. Say if that should go too.
    - [x] a tap anywhere below the "now" line opens the running timer for editing, as a tap on its block does
        - any distance below the line counts; with no timer running a tap there does nothing, as before
        - a tap on the dimmed area leaves edit mode, as for any run
        - one older UI test said a tap below the running timer does nothing; it now checks the case that still holds (nothing running), not skipped
    - Decided without asking: the timeline now always has 120 points of blank room below the end of today. Without it there is nothing below the line to tap late in the day (at 11:30 pm, half an hour: 28 points at the usual zoom, 8 zoomed out), and "now" sat at the very bottom of the screen. The line where tomorrow starts is drawn across it. Say if you would rather not have the blank room.
- [x] the timer-changing feature of the editor view should use the same setup as the home screen: no scroll, same size boxes, the three buttons at the bottom (asked 2026-12-26)
    - This is the popup you get in History by tapping a run that is already selected ("Change Timer" / "Running Timer").
    - [x] no scroll: it is Home's grid; what doesn't fit is on further pages
    - [x] the three buttons at the bottom: back, home, more, working as on Home (back also undoes a page turn). The path bar at the top (Back / Home / folder names) is gone, as on Home. Delete stays under the grid.
    - [x] same size boxes: the same three columns and margins as Home, so the same width; the height follows Home's rule (rows share the space, never under 52 points) and comes out within a few points of Home's, because the popup has a little more room than Home's grid.
        - Decided without asking: the popup now opens at full height only. It used to open at half height, and there iOS draws it as a floating panel, inset from the screen edges and shrunk to 96%, so the buttons could not be Home's size and only four rows fit. Say if you want the half-height popup back with slightly smaller buttons.
    - New with this: a "pick one from each" folder can be picked through in the popup (class, then activity), and the run is given to that combination; before, the popup only listed combinations that already existed.
    - Changed look: the run's current timer is the solid-colored button, as the running timer is on Home; the "Current" / "Tap to assign" lines are gone with the bigger buttons.
    - Home's grid and the popup now draw their buttons with the same code.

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
- [x] misc tracking (asked 2026-12-26)
    - [x] swiping up on the main title (the opposite gesture of what takes you to med tracking) takes you to a screen similar to med tracking but with a single button
        - the page slides up from the bottom over Home; swipe down on it to go back, or tap the handle at the top ("Swipe down to go back")
        - the swipe starts on the same header as the med swipe (the running timer and clock)
    - [x] the times the button is pressed get their own csv
        - `Timecard-Misc.csv`, one column, `time`; in Files › On My iPhone › Timecard and in Export… (now six CSVs)
    - [x] editable in the same ways as med tracking currently is
        - the most recent entry is shown; its date and time can be changed (not into the future); Delete asks first and then shows the entry before it
    - Decided without asking, easy to change:
        - the page is titled "Misc" and the button says "Record"; the file is `Timecard-Misc.csv`, to match `Timecard-Meds.csv` (you said "call it misc tracking")
        - pressing the button leaves you on the page, as on the med page
        - no count of presses is shown, only the most recent one
    - The med page looks and works as before; underneath, the two pages now share one page frame and the two logs one piece of log code.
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

Data safety (fixed on `review-fixes`):

- [x] a missing `timecard.json` with a good backup beside it starts the app empty without a word
    - an app with no timers and no runs now looks at its automatic backup (the mirror, else the newest dated copy); if that holds anything, Home says "A backup was found", what it holds and from when, with **Restore This Backup**
    - Decided without asking: it is offered, never restored by itself (an empty app can also be one you emptied on purpose)
    - an app that starts empty beside a backup with something in it also sets that backup aside first (`Timecard-Backup-kept-<date>-<time>.json`), because the first thing added — a Shortcut starting a timer, before you have even looked — would overwrite the mirror and today's dated copy
- [x] Restore keeps no copy of the state it replaces (the dated copies only cover earlier days)
    - the data file as it was is copied to `timecard-before-restore-<date>-<time>.json` beside it; restoring that file undoes the restore
    - Decided without asking: these copies are not cleaned up automatically (one per restore; delete them in Files)
- [x] deleting the last remaining run leaves it in `Timecard-Backup.csv` (the writer skips empty histories)
    - the CSV is brought down to its header when the app itself has seen the history emptied; an app that *starts* empty still leaves an existing CSV alone
- [x] a file copied over `timecard.json` while the app is in memory is overwritten by the next save
    - found the cause of half of it: coming back to the foreground the app saved (on `inactive`) just before it re-read the file, so anything put there in the background was always overwritten. It now saves only on the way out.
    - and if the file on disk is not the one the app last read or wrote when a save comes (other date or size, and other content), it is first copied to `timecard-replaced-<date>-<time>.json`
    - Decided without asking: a file copied in while the app is in the background is now picked up when the app comes forward (that is what the re-read was written for); Restore is still the recommended way

Wrong behavior (fixed on `review-fixes` unless noted):

- [x] editing a timer's name renames it on every keystroke, and the field holds the full path: backspacing `Work/Email` to `Work/` turns the timer into a root timer "Work" and the row vanishes mid-edit (`main` now refuses a name another timer has, fb575bb, but not a name that is a folder; adding one is refused, bca53f8)
    - the name being typed stays in the field; the timer (or folder, or option) is renamed on Return, on leaving the field, or when the page closes. A name that can't be used is explained while typing and dropped when the edit ends.
    - and a timer can no longer be renamed onto a folder's path at all (Return at `Work/` is refused: "A folder already has this name."), unless it is the folder's only timer, in which case the folder goes away with the move
- [x] typing through an existing group's name takes that group's color, and a `topLevelColors` key is left behind for each intermediate name (also skews the "distinct color" pick)
    - no intermediate names any more; and a new group now takes the first palette color no *current* group has, so leftover entries can't skew it
    - Decided without asking: colors remembered for names no longer in use are kept (old runs in History are drawn with them)
- [x] History is drawn an hour off after a daylight-saving change — already fixed on `main` (5200d17, `TimelineGeometry`)
- [x] History jumps by a day if left open across midnight (any increase in day count is treated as days added at the top) — from reading, not run
    - the view now moves only by what was added above the old top (`TimelineGeometry.hoursAddedAbove`); unit-tested, not watched across a real midnight
- [x] `now` in History is only refreshed on appear / foreground / "Now", so the running block and the red line stand still
    - refreshed every 15 seconds while History is up (not during a handle drag)
- [x] runs can be made to overlap: `updateEntry` checks no neighbors, and the drag clamp applies the one-minute minimum after the neighbor limit (the new `updateActiveRunStart` does the same: a running timer started under a minute after the previous run ended can be pulled back over it)
    - one set of limits (`RunEditing`), used by the store for every edit and by History while dragging
    - Decided without asking: when the two conflict, the neighboring run wins over the one-minute minimum (a run squeezed into a 30-second gap stays 30 seconds)
    - not done: runs that already overlap in your data are left as they are (nothing rewrites history on load); they are still drawn, so they can be found and fixed by hand
- [x] a gap fill is assigned to a neighboring run's timer even if that timer has been deleted
    - Decided without asking: it takes the run after the gap if that timer still exists, else the run before; only if both are gone does it use a deleted timer's name
- [x] restored or reloaded data is not checked for two timers on one path (noted in the old `CLAUDE.md`)
    - Decided without asking: on load, reload and restore the later one is renamed `Name (2)`, `Name (3)`…; both keep their ids and history. Nothing is merged or deleted.
- [x] a mood, focus or location row that can't be written is dropped without a word (`MoodView.record`, `MoodView.recordFocus`, `LocationTracker.record`); the new med page does show a failed write
    - mood and focus: a "Couldn't Save" alert, and the button doesn't light up
    - Decided without asking: a location that can't be written is shown in Settings (red, under the tracking switch), not on Home; it clears once one is written again
- [x] a folder's position is not stored: it sits at its earliest timer, so deleting that timer moves the folder — fixed by the and-or tree: a folder is a node with its own place among its siblings
- [x] `entries` is documented as sorted by start, but gap fills are appended
    - every run goes in through one sorted insert, and what is loaded is sorted

Performance and upkeep (fixed on `review-fixes`):

- [x] every change re-encodes the whole document and rebuilds the whole CSV on the main thread, per keystroke and per color-picker tick (about 84 ms per keystroke at 10,000 runs on this Mac)
    - no more saves per keystroke (rename when the edit ends) or per color-picker tick (the color is handed over when picking pauses for 0.3 s); the CSV backup is only rewritten when the runs changed
    - Decided without asking: a real change is still saved on the main thread before the call returns. Moving saves to the background would let the app be suspended with a change unsaved, and that trade is yours to make.
- [x] pinch zoom maps and sorts all history every frame (about 17 ms at 10,000 runs)
    - only the runs in the days being drawn are placed: about 30 ms down to about 1 ms per pass at 10,000 runs (debug build, this Mac)
- [x] `testInsideFolderOffersOneInheritedColorControl` never checks that the rows lack a color control
- [x] dead code: `neighborBounds(now:)` ignores `now`; `exportCSV()` has no callers (`syncBrowsePathAfterRename` was removed with the path bar)

For the and-or tree (what the new model should make impossible):

- [x] nodes with a stable id, one parent, an ordered child list; renaming changes a label only (`renameNode`), moving is a separate operation
    - not done: a color per node (color stays per top-level group)
- runs reference node ids only; deleting a node that has history archives it
    - not doing, following your answer "each combination is a timer": a run keeps one `timerID`, and the combination records which options it is made of. Say if you want it after all.
- [x] one kit function for every run insert and edit, keeping runs sorted and rejecting overlaps
    - `insertEntry` (sorted) for every new run; `RunEditing` for every edit
- [x] bump `schemaVersion`, and keep an untouched copy of the v1 file before converting

## Noticed while reading the repo (added by Claude, not yet prioritized)

- [x] UI-test seed depends on the time of day: `UITestSupport.seed()` pins "Overnight" to 23:30–00:30 but places the other runs relative to now, so for a few hours after midnight the seeded runs overlap
- [x] compiler warnings under Xcode 27.3: `ContentView.swift` used Combine types without importing Combine; `BackupWriter.swift` had an unused `try?` result
- [x] README says no signing team is committed, but `project.pbxproj` has `DEVELOPMENT_TEAM` set
    - your answer: fix the README. It now says the project has the author's team set and that anyone else picks their own; the project file was not touched.
- in Edit, the "already exists" message for a new timer appears under the add field, where the keyboard covers it (it was under the field before, too); the greyed-out Add button is what shows. Not changed.
- `TimecardStore.contents(ofFolder:)` is no longer called by the app (the Change Timer popup was its last user); its tests and `moveItems(inFolder:)` still use it
- `HistoryLayout.events` / `DayEvent` and `TimecardStore.moveTimers` are only used by their tests
    - left in place: they are yours, with your tests. Say if you want them removed.
- [x] stale doc comment: `HistoryZoomUITests` header says there is no focal-centering assertion
