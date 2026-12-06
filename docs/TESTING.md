# Testing

What the automated checks prove, and what only a person on a touchscreen can.

## Automated

`./verify.sh` runs them all: the public text check, the check that every word
shown asks the `gooseberry` catalog (`tools/messages.py`), the build, then
every test.

Each test makes a home of its own in a temporary folder, with its own notes
folder, settings and trash, and no connection to the desktop session
(`tests/TestHome.h`). No test reads or changes a person's notes, settings or
session.

| Test | What it proves |
| --- | --- |
| `tst_note` | The header is written and read exactly as `FORMAT.md` says; keys from a newer version survive an edit; another program's front matter, and a note opening with a rule, are kept whole as text; a header line that is not a key is kept as written; Windows line endings and a byte-order mark are read; a header never closed is text; a file with no header is an Inbox note, stuck to nothing; the first format's Belongs to is read as a window stuck to or a project's folder, and written again in the second without it; the folder is never a header key; a newer note is not changed; the first words are the title; a window's title gives the document's name; the five colours and a colour this version does not know |
| `tst_store` | A note is on disk from its first letter, typing after it once the writing pauses and on the way through long typing, and at once when the note is finished or on any other change; nothing is kept for an empty note; colour, folder and Stuck to are one change each, a folder chosen first waiting for the first letter, a move keeping the note stuck and unsticking keeping its folder; folders made, refused by name, kept empty, read from disk and from a file manager, renamed with their notes and workspace, and removed with their notes and ink sent to Inbox, the rest to the trash, and undone; a workspace's folder for its new notes; a move on the board never undone by typing waiting on the card; a first-layout folder brought up to date with each project's notes and ink in a folder of its name and their changed times kept; a note put back from the trash into its folder; a note planned on a day keeps its time of day; removing sends the note and its ink to the trash with the record the trash needs, and undo brings them back; tuck away and bring back; the board's places in order, Today, Inbox, the folders even empty, New folder, the windows with stuck notes and Tucked away, with counts and search by words, folder or window; changes made by other programs are read, a note moved in a file manager among them; another device's edit, brought just before typing here is written or while it waits, is kept as a note of its own; a file caught empty or half written never takes an open note's words, and a note emptied elsewhere is not trashed when its card closes; a move, a resize, a colour or a tuck made while typing waits survives the typing; a missing folder is made again, and one that cannot be written says so; one note is pinned at a time; other files in the folder are left alone; a folder or note from a newer version is left alone |
| `tst_keep` | A second copy of the test types a note and is ended as a crash ends a program, after one letter, mid-sentence and after a pause, and as a logout ends it mid-sentence; after a pause or a logout the note is all there, a crash mid-sentence keeps it up to the last pause, nothing half-written is left beside it, and it is back on the board after a restart; the colour list is kept for every note, the five first until arranged, a colour made added once at its end, moved and taken out, the five included, a full list giving its last place to a new one, and a new note taking the first colour, or the accent once none is left |
| `tst_planner` | Reminders, done and checklists kept in the note, read back as written, and a reminder this version cannot read kept as it was; a due reminder is recorded in its note before it is told, then never shown again, through a look at the clock or a restart; one not yet due waits and comes on time, within a second; with nothing to show it, it waits unrecorded; "next time this opens" only for that document in that application, once; In 10 minutes is a new reminder; recording a reminder shown leaves the note's changed time alone; a reminder shown while typing waits for a pause is not lost when the typing is written; on the card, a reminder is kept at once, a new one shown again, and "next time this opens" only for a note written on a window; checklists made from text, ticked, added to, taken back, with their heading; Today holds the notes planned for today and those written today, the planned ones on the planner rather than among the ideas; the planner's day strip, rows in time order with Done and the next one to come, the days ahead, another day chosen; and what Remind offers through the day |
| `tst_stuck` | A note's place on its window is written to three places and read back, left out when never placed, and one this version cannot read kept as written; its size the same way, in whole pixels; only open windows with stuck notes that are not tucked away are told, with their count, the top note's colour and the notes newest first, the ones brought up marked, and those folded into a dot marked as well; a window is found by its id, with or without braces, then by its title without the compositor's ` <2>`, the application choosing between same-titled windows, and a title only one window has found whatever its class; while a note is typed on, the notes keep the order they had |
| `tst_product` | The name the person sees is Notes where Shuffle's Bottom Surface is installed and Gooseberry elsewhere; Shuffle is found by that folder alone; messages from the notes folder use the name, and the folder itself keeps `Gooseberry` |
| `tst_reminders_bus` | Reminders as the desktop shows them: the real Gooseberry on a bus of the test's own, with the test standing in for the desktop's notifications. With nothing to show notifications a due reminder waits unrecorded, then is shown once something can; the notification carries the note's first words, when and where, Open, Done and In 10 minutes, Gooseberry's own entry, and the desktop's own time on screen; one due while Gooseberry runs is shown on time, once; Done marks the note done and In 10 minutes sets a new reminder ten minutes on; started again, Gooseberry shows nothing it has shown |
| `tst_quicknote_bus` | The quick note's session-bus interface, used by a client that loads none of Gooseberry's code against the real Gooseberry, on a bus and in a home of the test's own: the version; Start gives an empty note and its choices and keeps nothing; text, colour and Belongs to are on disk when each call returns, and nonsense is refused; Folder's choices, SetFolder making a folder and moving the note into it and back to Inbox, SetStuck sticking and unsticking with the note's own window offered, and a bad folder name refused; Start resumes the open note; the stuck notes interface's version, no windows told and nothing toggled, shown, started or stuck, and a pause taken, where the desktop reports no windows; a change made to the file elsewhere comes back as Changed; Done, Tuck away, and Remove to the trash with Undo; OpenBoard opens the board and BoardShown follows with the caller's token; Find looking through every note by its words or its folder's name, tucked away ones included, with its excerpt; what Remind offers, a reminder set, refused and taken away, and a checklist made, ticked and turned back, each on disk when the call returns; Edit opening a kept note, OpenOnCard handing a new note with its words, or a kept one, to the card, finishing the one a search had open, and refusing a note that is not there, and one note pinned at a time, told as it changes and unpinned when tucked away; Read giving the whole of a note and changing nothing, and nothing for an id that is not one; Create keeping a note in Inbox and in a folder named in any case, while a note open in the session keeps its words and is told nothing, and keeping nothing, with a problem, for a folder that is not there or no words; and every tool in `notes.json` naming a call the interface answers, with its arguments in order |
| `tst_install` | An install in a folder of the test's own puts `notes.json` in `good-input/capabilities` under the data folder, the same file as in `data/`, and `uninstall.sh` lists it to remove |
| `tst_spread` | The quick-note card in Kadunce's card workspace, the real card and board against a stand-in Kadunce on a bus of the test's own: without Kadunce, with an older one or a newer protocol, refused the centre, or outside Spread and an Active card, the card stands alone and asks nothing; in Spread it asks only after the version is exactly 1, with its own bus name, object and interface, is drawn at the given place and takes only the presses there; All notes gives the centre back once, opens the board's own window and puts the card away, asking Kadunce neither to grow the card nor to place the board; put away it gives the centre back once; dismissed it closes, keeping the note, and asks nothing back; over an Active card there is no guest, and All notes opens the board's window the same way |
| `tst_screens` | The quick-note card and the board, drawn off screen and used by tap and keyboard: the card is the size of the desktop's search, 840 by 704, centred, and trimmed by a smaller screen, and keeps above the on-screen keys, rising only as far as it must and then shortening, and never closer than a 10 px gutter to Shuffle's Context Bar, whose height is read only from a presenting bar of the known schema; the note's words sit in a centred writing column no wider than 680 px, its margins equal either side and growing with the card and, past a hairline, one 44 px line holding the folder, the window, the controls and All notes, nothing rarely needed laid out at rest; All notes asks for the board's window and leaves the card as it is; a note opened from Search's Notes has ‹ Notes on top, out of the page's way, and it and `Esc` take the way back, while `Esc` on any other note puts the card away; a tap beside it leaves it up, and its close button puts it away; once settled, the keyboard moving to another window leaves it up; the cursor is in the note when the card opens; a finger's tap on its words, or on a checklist item, asks for the on-screen keys again once it lifts, with the cursor on the line it landed on, and a mouse asks for none; words on the page held with a finger come whole, dragged across with a mouse come as dragged, and copy with Copy and `Ctrl+C`, the note unchanged; on a note stuck over a window, words dragged across with a mouse are selected without moving the note, the surface takes the keys only while they are or the note is typed on, Copy copies them, a tap lets them go and the next types on the note where it stands, the cursor at its end, what is typed handed on to be kept, words changed elsewhere reaching it, and `Esc` ending it, a finger held on a code takes it whole, a finger dragged without a hold still moves the note, and a right-click copies all; a checklist over a window keeps its boxes while typed on, a tap typing in the line it lands on, Return starting a box under it and Backspace in an empty one taking it away; folded, the notes are one 44 px dot at the top note's top-right corner, the only place the surface takes presses, and a tap on it opens them; its corner resizes it with a mouse and with a finger, without opening it, the size let go at kept and the words given the room; typing keeps the note; the note is written on paper in its own colour, dark ink on a light one and light ink on a dark one, the text cursor in the ink, the colour at the top-left corner of the quick card and of a Card, a note as a Card frameless with Back to quick note, Minimize, Full screen and Close along its top, the lists keeping the desktop's colours; the colour's dot lays out the one colour list and one tap chooses, a colour made or typed as hex is kept at its end, and Edit takes one out; Folder and Stuck to are filled in, each opening its choices with a tap and choosing with one more, the open windows listed with the one in front first, and Don't stick keeping the folder; a new folder is named once, and a name that cannot be one says why; Copy all, Pin, Tuck away and Remove, under More, show only for a kept note, and Pin to the panel and Unpin from the panel pin it and take it off; the board opens on Today, opens a note, tucks one away and brings it back, and starts a new note in the place shown; the places in one row along the top under Find or start a note, Today first, Inbox first among the folders, then the windows, each with a window's mark, Tucked away, and New folder last; a held note carried to a folder moves there without opening, and one carried to the trash goes there and comes back with Undo; New folder made in one tap, shown with its name selected to type over, and numbered when the name is taken; the workspace's folder chosen; a folder renamed in place, and removed with its notes to Inbox and undone; every target is at least 44 pixels; words no note has offer Start a note with them, and it or Enter starts one in Inbox; Remind offers the quick times, next time this opens and Pick a time, a choice is kept and the pill says when, the cross takes it away, and Pick a time steps the day with its arrows, offers quick times and rolls hour, quarter hour and AM or PM in boxes stepped by arrow, wheel, swipe or typing, never before now; Checklist turns lines into items under their heading, always with a title line on top, empty and saying Title until written, a single line written first becoming the title and a list starting with an item offering Title above it, ticks in place, Enter starts an item, Backspace in an empty one takes it, the line written scrolls into sight, and Checklist again gives the text back; a day named, lines begun with "- " and a #word offer a reminder, a checklist and a folder under the note, each taken with a tap and offered no more; a word the dictionary does not know has a line under it, and with the cursor in it offers what it might have been, put in place with a tap and the note kept, or Add to dictionary, after which no page marks it; the word still being typed has no line until the cursor leaves it; the words spelling leaves alone, names, codes, keys and serials, links, addresses, paths and #folders; on a note stuck over a window, lines and fixes only while it is typed on, a fix handed on to be kept; the board's Today as the mock-up draws it, with the day strip and its dots, the planner's rows in order with the next one marked and a done one struck through, the days ahead, the ideas with no date beside it and a checklist as heading and items, a tick marking done and undone, a row opening its note, another day chosen, an idea carried to tomorrow planned at nine, and the strip on its own line in a narrow window |

With `GOOSEBERRY_SCREENSHOTS` set to a folder, `tst_screens` saves a picture of
each screen there, to compare with the mock-up by eye.

## By hand

Run these after installing, on a touchscreen. The real test is a week of
daily use: no note lost, and capture fast enough that nothing gets written
somewhere else instead.

### Capture and keep

1. Over a document, hold Gooseberry and tap New note. The card opens in the
   middle of the screen with the cursor in the note and the on-screen keys up,
   the whole card above the keys and every control reachable; the note is stuck to
   nothing, and Stick to a window lists the document first. Tap Gooseberry: the board opens as an ordinary window.
2. Type one letter and nothing else, then tap the card's close button. Open
   the board: the note is there under Today.
3. Write a note, choose a colour and a folder, and finish it. Each choice is
   one tap; the note is on the board in that colour, in the folder.
4. Write a note, pause a moment, and while the card is still up, end
   Gooseberry the hard way (`pkill -9 gooseberry` in a terminal). Open
   Gooseberry again; the note is on the board, whole.
5. Write a note and log out without closing the card. Log in: the note is on
   the board, and New note brings the card up at once.
6. Tuck a note away from the board; it waits only under Tucked away. Tap it
   there; it goes back where it was.
7. Remove a note. It is in the desktop's trash, and the trash can put it back.
8. On the card, tap All notes: the card goes and Gooseberry's own window opens
   on the board, with its title bar. Tap a note there: the card comes up on
   that note.
9. Open the notes folder, `~/Documents/Gooseberry`, in a file manager: one
   Markdown file per note, readable in any editor.
10. On an account that has never used Gooseberry, start it: the board holds
    one note, "Welcome to Notes" under Shuffle and "Welcome to Gooseberry"
    elsewhere, in Inbox and stuck to nothing. Open it: a reminder for
    tomorrow and Keep in Ideas are offered under it. Remove it, end Gooseberry and start it again: it does
    not come back. An account that already had notes never shows it.

### In Kadunce

Only a real session shows whether Kadunce and the card move together. With
Kadunce installed and set up:

1. Open Spread, hold Gooseberry and tap New note. The card sits in Spread's
   centre, the cards on either side moved in to make room, as with the
   desktop's search; the keys come up and the card stays above them. A tap on a
   card beside it is Spread's.
2. Write a word, then tap All notes. The card goes and Gooseberry's own window
   opens as a card of its own, with its title bar.
3. Open Spread, open the card with New note, and put the card away. Spread is
   as it was.
4. With the card in Spread's centre, open the desktop's search. The card
   closes, its note kept, and the search takes the centre.
5. Over an Active card, open the card with New note, then tap All notes. The
   card goes and the board's window opens as any other window does there.
6. Without Kadunce running, steps 1 and 2 behave as in § Capture and keep.

### Reminders and checklists

Every reminder should come on time, and none twice.

1. Write a note and tap Remind. The times offered fit the hour of the day; tap
   one. Remind says when, and the note is on the board's Today planner, or on
   its day in the strip.
2. Set a reminder two minutes ahead with Pick a time, put the card away and go
   back to work. The desktop's notification comes on the minute, with the
   note's first words, when, and its window or folder. It goes away by itself and
   waits in the desktop's history.
3. Tap a reminder: the note opens on the card. Tap Done on another: the note
   shows Done on the planner, struck through. Tap In 10 minutes on a third: it
   comes back once, ten minutes later.
4. Set a reminder a few minutes ahead, then log out before it comes, and log
   in after: it is shown once, at login. Restart Gooseberry: nothing is shown
   again.
5. Set a reminder a few minutes ahead and let the computer sleep past it. On
   waking, it is shown within half a minute, once.
6. Over a document, write a note and tap Remind, then Next time this opens.
   Close the document and open it again: the reminder comes then, once.
7. Make a checklist from a few lines, tick an item with a finger, add one with
   Enter on the on-screen keys, and take one away with Backspace. On the board
   the list reads as its heading and items, the ticked one struck through.
8. On the board's Today, tick a planned note done and untick it; tap another
   day in the strip, and a row to open its note.
9. Open a note with a reminder in a text editor: `remind`, `reminded` and
   `done` read plainly, and a checklist is `- [ ]` and `- [x]` lines.

### Spelling

1. On the quick note, type "Pick up thier keys". While "thier" is being
   typed it has no line; after the space it has a red one. Tap in the word:
   their and other fixes show under the note, then Add to dictionary. Tap
   their: it is in place, the line gone, the cursor after it.
2. Type a made-up word, tap in it, and tap Add to dictionary. The line goes,
   and Kate no longer marks the word either.
3. Make a checklist and misspell an item: it has its line, and a tap in it
   offers the fixes under the note.
4. Over a window with a stuck note, the note shows no lines. Tap it to type,
   misspell a word and tap in it: the fixes show along the note's foot, and one
   tapped is kept.
5. Type a made-up key such as `SHUF-QRTX-7HJK-WBNV-23MP`, then `qrtx-hjkm-wbnv`
   and `NASA`: none has a line. A misspelt word beside them has only its
   line, its letters in the note's own colour.

### Folders

A folder should be easy to start before its work exists, and notes should sort
themselves without opening a menu.

1. Over a notes folder in the first format (`FORMAT.md` § Versions), note
   which projects the board shows before installing. After, each is a folder
   on the board with the same notes, and `~/Documents/Gooseberry` has a folder
   of each name. Notes that were on a window are under Stuck to windows.
2. On the board, tap New folder. The empty folder shows with its name ready to
   type over; type one and press Enter. It stays after Gooseberry is restarted.
3. Under the folder's name, tap New notes on (this workspace) go here. Over a
   document, open the card with New note: Folder names that folder and Stuck to
   names the document. Write a line; the note is in the folder and under the
   document's window on the board.
4. On the card, tap Stuck to: the open windows are listed, the one in front
   first. Tap another; then Don't stick to a window. The folder never changes.
5. With a finger, hold a note on the board until it lifts, carry it over a
   folder and let go: it moves there, and the board did not scroll. Carry one
   to Trash and tap Undo; carry one to tomorrow on Today's strip.
6. Rename a folder, then remove it: its notes are in Inbox, and Undo puts the
   folder and its notes back.
7. In a file manager, make a folder inside `~/Documents/Gooseberry` and move a
   note's file into it: the board shows both within moments.

### Notes on windows

Notes on windows should never need putting away by hand. These need a title
bar that draws Gooseberry's dot, such as Shuffle's, and Kadunce for Spread.

1. Over a document in an application with Shuffle's title bar, write a quick
   note stuck to it. A dot in the note's colour shows left of minimize; a
   second note shows the count 2 and the newer note's colour.
2. Tap the dot: the notes show over the window, at its top-right, the newest
   on top. Hold one and move it; let go. Tap the dot to put them away and again
   to bring them back: the note is where it was let go. Hold a word on a note
   until it is selected, slide on to take in the next line, tap Copy, and paste
   into the window: the words arrive. Drag across a note's words with the
   touchpad, press `Ctrl+C`, click into the window and paste: the same. Open
   the note and do both again on the card's page. Drag a note's bottom-right
   corner larger, put the notes away and bring them back: it keeps its size.
3. Resize the window and bring the notes up: each keeps its place in
   proportion. Move the window while they show: they follow it.
4. With the notes up, tap in the window around them: the window takes the
   tap and the notes fold into a dot at the top note's top-right corner, with
   the count when there are several. Tap the dot: they open where they stood,
   the top note's cursor in it and the keys up on a touchscreen. Bring another
   window to the front: they fold and step aside, and the dot is back when
   this one is in front again. Tap a note: the cursor is in it where it
   stands, and no card opens; type, tap the window, and the notes fold; open
   them, and find the words there and on the board. A + shows left of the
   dot while they are up: tap it, write a note, and close the card: the new
   note is up over the window with the others. Tap the dot: they go, the +
   with them, and stay gone until the dot is tapped again.
5. In a web browser that draws its own top bar, stick a note: there is no dot
   in the title bar. Open Spread and tap its stack: the card opens with the
   notes up over the window, and nothing comes up over the card. Tap the page:
   they fold into the dot on the window; tap it to type on the top note.
6. Open Spread: notes that are up step aside, each note moved on its window
   stands on its card in the same place, scaled with the card, faint while its
   notes are put away, and notes never moved make a stack at the card's
   bottom-right, the same size on every card, with its count; notes folded on
   their window show as their dot, and a tap on it opens the card with the top
   note ready to type. With a note at the window's top-left, open and close
   Spread slowly: the note moves with the window as one picture, never
   starting from the corner. Tap the note:
   the card opens with it out on the window, the cursor in it and the keys
   up; type, and nothing comes up over the card. Tap a card's stack: the card
   opens with its notes up. Hold a note and carry it to another card: it is
   stuck to that window now, on the board too.
7. Tuck a note away on the board, or unstick it: the dot and the stack count
   down, and go when no note is left.
