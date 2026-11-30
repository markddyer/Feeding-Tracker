# The whole log as a spreadsheet

**Asked by Parent A on 28 Nov 2026.** Every entry of the log in one spreadsheet file, as a backup kept outside the app and for anyone who wants to work with the numbers. It was in the plan's Phase 2 ("CSV and JSON export", `02-plan-v1.md`). The journal's own export (firsts with their photos, `07-milestones-journal.md`) stays as it is.

## What the app does (decided 28 Nov 2026)

| # | Question | Choice |
|---|---|---|
| LE1 | How it is laid out | **A) One file, one line per entry**, with a Kind column to sort or filter by. Not B (a bundle of files, one per kind). |
| LE2 | What goes in | **A) Everything**: the entries, the parents' notes, who logged each entry and who did it, and medicine amounts as typed. It is the household's own copy; it leaves the phone only when a parent sends it. Not B (no notes, no names). Photos are never in it (the journal's export has them). |
| LE3 | Where | **A) A share button at the top of the History tab**, as on the health visitor summary. Not B (a line in Settings). |
| LE4 | How careful | The same short way as "Bottles through the day" (BT3) and the health visitor summary (HV5): this plan, the build with tests, a Codex review, the full suite, then Test Log on the Duo. CSV only: JSON was left out, as it is for other apps, not for the parents. |

## The file

- **A CSV file** (comma-separated values), UTF-8 with a byte order mark so Excel reads "·" and accents, lines ending CRLF. Numbers and Excel open it at once, on the phone or a computer.
- **Named** "Baby, whole log to 28 Nov 2026.csv" (the baby's name, made safe and cut to 40 characters so the date always shows, or "Little Log" with none). The share sheet shows "The whole log, as a spreadsheet"; the name and the lines are made together, from one copy of the household taken when an app takes the file.
- **Columns:** Date, Start, End, Minutes, Kind, Details, Formula ml, Expressed ml, Left breast min, Right breast min, Pumped ml, Weight kg, Length cm, Head cm, Note, Logged by, Done by, and (since 30 Nov 2026, `18-feeds-per-kilo.md`) Made up ml at the end, so a sheet built on the first 17 still lines up. A bottle with both amounts reads "expressed milk 90 of 120 ml" in Details, and a milk column holds 0 for a bottle left whole.
- **One line per entry, oldest first**, by its start. Every kind: Feed, Pumping, Sleep, Nappy, Growth, Medicine, First, Bath; a kind from a newer app version by its own name.
- **Times** on the household's clock: Date "2026-11-27", Start and End "02:10". An End on a later day carries its date ("2026-11-28 05:40"). Minutes is the real time between them (a clock change makes it neither longer nor shorter). A feed or sleep still running has no End.
- **A kind from a newer app version** keeps its own name, with "Details from a newer app version"; so does an entry whose details this version can't read.
- **Details** in plain words: a feed's sides in order and its bottles ("Left, right; formula 120 ml"), a pumping session's sides ("Left 60 ml, right 50 ml"), a nappy ("Wee and poo, yellow, loose"), a medicine and its amount as typed ("Vitamin D, 1 drop"), a first's title; details from a newer app version say so.
- **Who:** "Logged by" is the parent whose phone logged it; "Done by" is who did it, as History shows it (`WhoDidIt`: chosen, or worked out by the starting rule).
- **Left out:** deleted entries, other babies, and the copy of an entry logged on both phones (hidden as on every screen, D11 C and D12 A of `09-who-does-what.md`). Photos and videos.
- **Safe to open:** a cell that would start like a formula (=, +, -, @, their full-width forms, or a tab or line break before them) starts with an apostrophe, so a spreadsheet opening the file shows it as words. The parents' own words (details, note, names) are always in quotes, and any cell with a comma, a semicolon, a quote or a line break is quoted (RFC 4180). A spreadsheet may still change how a cell looks once opened (Excel reads "00123" as 123); the file itself holds the words as typed.
- **Numbers as logged:** weights from the stored grams ("3.981"), lengths from the millimetres ("54.5"); a breast side timed at 0 minutes says 0, one with no time is blank; an end saved before its start (a clock set back) has no Minutes.

## Rules

- Facts only, as everywhere: the file holds what was logged, nothing worked out about the baby.
- Nothing new is stored and nothing is sent: the file is made when the share sheet asks for it, in the exports folder, which goes at the next launch. Alerts don't read any of it.
- The CSV is made by a pure function in FeedingCore (`logExportCSV`), tested on Linux.

## Built (28 Nov 2026)

- `FeedingCore/Sources/FeedingCore/Insights/LogExport.swift`: `logExportCSV`, `csvCell`, `fixedPoint`. Tested in `LogExportTests` (12, with a CSV reader over the whole text: the 17 columns, a feed's cells, order and what is left out, midnight, both clock changes, a 30-minute time zone, a newer version's kind, numbers as logged, an end before its start, quoting and formulas).
- `App/Home/LogExport.swift`: the file (`LogExportFile`, `LogExportRequest`) and History's button (`LogExportButton`). Tested in `LogExportTextTests` (the name; the real file with its byte order mark, and a feed logged on both phones as one line). Tap test `LogExportFlowTests`.
- **Codex reviewed the build** (`gpt-6.2-sol`, about 156,000 tokens): 9 findings and test gaps. Fixed: CRLF inside a note (one Swift character) now quoted (1); more formula starts caught, and the parents' words always quoted (2); weights and lengths from the stored units, a 0 kept (3); an end before its start has no Minutes (4); a newer kind keeps its name and says so (5); this plan says what a spreadsheet may still change (6); the name and lines from one copy, a long name never cutting the date (7); History's check is light, and the file is made away from the screen (8); the file written whole and its folder removed if the write fails (9); the tests read the whole text, and the real file is written in a test. **Not changed:** after a clock is set back, an entry "after now" may lose its "Done by" until the clock is right again, as on History (4, second half); the share sheet's tap test checks the offer, not a saved file (Save to Files can't be driven reliably).

## What was built, in order

1. `FeedingCore/Sources/FeedingCore/Insights/LogExport.swift`: `logExportCSV(_:babyID:timeZone:names:doneBy:)`. Tests in `LogExportTests`.
2. `App/Home/LogExport.swift`: the file (`LogExportFile`, a `Transferable`) and History's share button.
3. Tap test `LogExportFlowTests` (History's button offers the file).
4. Codex review of the build, the full suite, then Test Log on the Duo.
