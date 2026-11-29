# For the health visitor

**Asked by Parent A on 28 Nov 2026.** A summary of the log to show at a health visitor's visit: feeds, nappies, sleep, weight and medicines over the last days, on the phone and as one page of paper. It was in the plan's Phase 3 ("Summaries for the health visitor", `02-plan-v1.md`). It fits the intended purpose (`12-ai-insights-gauntlet.md`): it helps the parents read their own records and take them to the health visitor. It does not assess the baby.

## What the app does (decided 28 Nov 2026)

Parent A chose from side-by-side mockups (kept outside the repo in the gstack design folder `designs/health-visitor-20261128/`, with `approved.json`):

| # | Question | Choice |
|---|---|---|
| HV1 | How it looks | **C) Averages, then day by day.** Short blocks for feeds, nappies and sleep (each number a day on average, with the lowest and highest day in brackets), then a table with one line for each day and an average line, then weights and medicines. Not A (the table alone) or B (the averages alone). |
| HV2 | How many days | **A) A switch: 7 days, 14 days, or From a date.** Whole days only, ending yesterday: today is left out, as it isn't over. From a date picks the first day (the day of the last visit, for example). Not B (7 days with arrows) or C (from the last summary shared). |
| HV3 | A paper copy | **A) Yes.** The share button makes a PDF on A4, always in the day look, to print, AirDrop or email. Not B (the screen only). |
| HV4 | Where | **A) A tile on the Graphs tab**, under "Who did what". One tap opens the summary. Not B (Settings) or C (History). |
| HV5 | How careful | The same short way as "Bottles through the day" (BT3): this plan, the build with tests, a Codex review of the build, the full suite, then Test Log on the Duo. No AI is in it, so no model tests. |

## The page

- **Top:** "For the health visitor" (the screen's name), the share button at the top right, and under the title "Baby · 5 weeks old · Sat 21 to Fri 27 Nov" (the baby's age today; no age with no birth date). Then the switch: **7 days · 14 days · From a date**. From a date shows a date picker, from the first day logged to yesterday. Each phone remembers its choice and its date.
- **Feeds** (`bottle` label colour): Feeds a day, (lowest to highest); Breastfeeds a day · minutes a day (only with a breastfeed in the span); Bottles a day in ml (lowest to highest), and "Formula · Expressed" a day when both were given; Longest time between feeds, on average (the mean of each day's longest gap, over the days that had a gap: a day with no gap has no longest gap, so it isn't counted as 0).
- **Pumping** (only with a pump in the span): Pumped a day in ml (lowest to highest), and sessions a day.
- **Nappies** (`wee` label colour): Wet a day, Dirty a day, each (lowest to highest); Poo colours: each colour logged, with its swatch and count ("Yellow 18 · Green 4"), in the poo panel's order. A poo with no colour isn't in this line.
- **Sleep** (`sleep` label colour; only with a sleep in the span): Asleep a day (lowest to highest), and the longest sleep with its day ("4h 36m on Wed 25").
- **Day by day:** a table, newest day first: Day, Feeds, Bottles ml, Breast min, Wet, Dirty, Asleep, then "A day" (the averages). A column with nothing in the whole span is left out (a bottle-only household has no Breast min). At the accessibility text sizes each day is a short block of lines instead. VoiceOver reads each day as one sentence.
- **Weight:** each weight logged in the span, newest first, in kilograms with pounds and ounces, and length and head when logged; under them "+ 180 g since 19 Nov" (the newest weight minus the oldest shown; with one weight, minus the weight before it). With none in the span: "Last weight logged: 3.62 kg on Thu 12 Nov".
- **Medicines:** each medicine logged in the span, by name: "Vitamin D · 7 times · on 7 days". Never an amount or a dose (the hard rule on doses), and never a next time.
- **Nothing yet:** with no whole day logged yet, "Nothing logged before today yet."
- On the open Duo: the blocks on the left, the table, weight and medicines on the right.

## The paper copy

- One A4 page (595 × 842 points) for up to 14 days, always in the day look, as `round1.html` shows: the baby's name, "Born Sat 24 Oct 2026 · 5 weeks old", and at the right "From our own log in Little Log", the span ("Sat 21 to Fri 27 Nov 2026 · 7 days") and "Made Sat 28 Nov 2026, 15:20". Then the blocks two across, the table, weight and medicines. At the foot: "The parents' own log, added up by the app. Days run midnight to midnight. Not a medical record."
- **Pages are planned by measuring each part** (Codex review, 2): the top, the averages, the table (newest day first), then weight and medicines, in that order, each on a page with room for it. Up to 14 days usually fit on one page. A longer table goes on over the pages after, with the name, the span and "Day by day" over it and its headings on each page; it starts on a fresh page rather than leave fewer than 5 rows at a page's foot. "Page 2 of 3" at the foot when there is more than one page.
- The file is named "Baby, 21 to 27 Nov 2026.pdf". It is made when the share sheet asks for it (`Transferable`, as the journal's Share card), in the exports folder, which goes at the next launch.
- **What it holds:** the baby's name and birth date, and the counts above. **Never:** notes, who did what, medicine amounts, AI words, firsts or photos. It leaves the phone only when a parent sends it.

## Rules

- **Facts only.** The baby's own numbers: averages, lowest and highest, counts and lengths. No "normal", no targets, no red or green, no "enough", "too little", "good" or "low". What the numbers mean is for the health visitor (the hard rule on verdicts). Green is not used: it means pumping.
- **Whole days only**, midnight to midnight in the household's time zone, as on the Graphs tab, wherever the phone is. The span ends yesterday. It starts no earlier than the first day a feed, pumping, sleep, nappy, growth or medicine was logged (the kinds it counts; a bath alone doesn't start it, as its days would count as 0 in every average), and says how many days it really has ("3 days").
- **Every day in the span counts** in the averages, a day with nothing logged as 0, as on the Graphs tab: the summary is the log as it is. The longest gap is the one exception (above).
- **The same counting as the graphs:** a feed counts on the day it started (`graphDays`), a bottle's amount at its feed's start, sleep cut at midnight (`rhythmDays`), a nappy with wee and poo counts once in each, a feed logged on both phones once, deleted entries and other babies never, nothing after now (a clock set back).
- **Numbers:** counts a day to one decimal ("7.3"), amounts to the whole ml, the lowest and highest day as they were (Codex review, 8). The brackets are left out when every day was the same ("7", not "7 (7 to 7)").
- **The longest gap of a day** is the longest time from one feed's start to the next ending that day (`GraphDay.longestGap`).
- **The longest sleep** is the longest stretch of sleep (sleeps logged on both phones joined) that started in the span. A sleep still running isn't counted.
- Nothing new is stored in iCloud: no schema change, no new shared setting. Alerts don't read any of it.

## Built (28 Nov 2026)

- `FeedingCore/Sources/FeedingCore/Insights/VisitSummary.swift`: `visitSummary(_:babyID:timeZone:dayHours:from:to:now:)` and `visitFirstDay`. Tested in `VisitSummaryTests` (19: the span ends yesterday and starts at the first day logged, midnight, both clock changes, a 30-minute time zone, travel, a clock set back, deleted entries and other babies, the gaps, pumping, nappies and poo colours, sleeps joined, a running sleep, a sleep ending after now, weights, medicines).
- `App/Graphs/VisitSummary.swift`: the tile (under "Who did what" on Graphs), the page, and the words (`VisitText`). `App/Graphs/VisitSummaryPaper.swift`: the PDF (`VisitSummaryPDF`, `VisitPaper.plan`, which measures each part). Tested in `VisitTextTests` (11, with the verdict-word check, and the PDF's own text checked for every day, the foot, and no note or medicine amount).
- Tap tests `VisitSummaryFlowTests` (the tile, 7 and 14 days, From a date, a picked first day, the share sheet offering the PDF); the audit's `testVisitSummary`. Screens: `-openScreen visit`.
- **Codex reviewed the build** (`gpt-6.2-sol`, about 146,000 tokens): 14 findings. Fixed: the PDF's pages planned by measuring each part, so a crowded fortnight or a long table never runs off the page (2); the PDF written as a file in the exports folder, and a failed drawing is an error, not an empty file (3); a sleep whose end is after now isn't the longest sleep (5); the longest gap's average explained in this plan (7); whole ml, and the lowest and highest day as they were (8); the date picker reads the day kept, between the first day logged and yesterday (9); the page moves on at midnight itself (10); "the first day logged" defined in this plan (11); two weights on one day kept apart, and the last weight before the span shown beside a length alone (12); the averages at the largest text sizes, wet and dirty columns each only with something in them, and the poo colours one under another at large text (13); the PDF tests (14). **Not changed:** a medicine's name is the parents' own words from their own list, so it is printed as written (1); copies logged on both phones are hidden as on every screen, by the parents' choices D11 C and D12 A of `09-who-does-what.md`, so the summary agrees with the graphs (4); a feed hidden as a copy after a clock is set back is the same on the Graphs tab, and is left for now (6).

## What was built, in order

1. `FeedingCore/Sources/FeedingCore/Insights/VisitSummary.swift`: `visitSummary(_:babyID:timeZone:dayHours:from:to:now:)` gives `VisitSummary` (the days, the averages and ranges, poo colours, the longest sleep, weights, medicines, pumping). Tests in `VisitSummaryTests`: midnight, both clock changes, a 30-minute time zone, travel, a clock set back, deleted entries, other babies, a feed on both phones, a span before the first day, no sleep, a running sleep.
2. `App/Graphs/VisitSummary.swift`: the tile, the page, the date picker and the words (`VisitText`, tested in `VisitTextTests` with the verdict-word check).
3. `App/Graphs/VisitSummaryPaper.swift`: the A4 page(s) and the PDF (`VisitSummaryPDF`, tested: one page for 14 days, more for 30).
4. Feeding Dev: `-openScreen visit` (with `-visitRange fourteen` or `-visitFrom 2026-11-01`). Tap test `VisitSummaryFlowTests`; the audit's `testVisitSummary`.
5. Codex review of the build, the full suite, then Test Log on the Duo.
