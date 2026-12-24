# TODO

Order of work: bug fixes, then things to change, then features to add.

## Bug fixes

- [ ] why did the admin event that lasts all summer come back? or maybe minmax was responsible for that?
- [ ] why does the app lose track of the data file sometimes?
- [ ] why do folders with a single timer not display that timer sometimes? but then they start displaying it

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

## Noticed while reading the repo (added by Claude, not yet prioritized)

- [ ] UI-test seed depends on the time of day: `UITestSupport.seed()` pins "Overnight" to 23:30–00:30 but places the other runs relative to now, so for a few hours after midnight the seeded runs overlap
- [ ] `TimerEditRow` renames on every keystroke, which leaves a `topLevelColors` key behind for each intermediate name of a root timer (read from the code, not confirmed by running)
- [ ] compiler warnings under Xcode 27.3: `ContentView.swift:61` uses Combine types without importing Combine; `BackupWriter.swift:44` has an unused `try?` result
- [ ] README says no signing team is committed, but `project.pbxproj` has `DEVELOPMENT_TEAM` set
- [ ] dead code: `HistoryLayout.events` / `DayEvent` and `TimecardStore.moveTimers` are only used by their tests
- [ ] stale doc comments: `HistoryZoomUITests` header (says there is no focal-centering assertion) and `HomeView.folderBrowser` ("subfolders first")
