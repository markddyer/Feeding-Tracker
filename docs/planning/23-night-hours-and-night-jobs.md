# Night hours in Settings, and a dot for every night job (4 Dec 2026)

Two asks from Parent A on 4 Dec 2026, planned together because both are about what "night" is.

1. "For the information about activity last night, what counts as nighttime? … It would be good to
   be able to configure that in settings." Night is 21:00 to 07:00 everywhere, with no control.
2. On the "Who did what · last 7 nights" tile, Wednesday showed one dot for Parent B and three for
   Parent A, though Parent B did much of that night. The dots were only wake-ups (a sleep ending),
   lettered by whoever tapped Woke up or Start feed. "I think the dots should represent actions
   taken by a parent. So things like feeds and nappy changes. As well as logging a wake up."

## Decisions (Parent A, 4 Dec 2026)

| # | Question | Answer |
|---|---|---|
| NH1 | Night hours | **A) One shared "night" setting** in Settings, for both phones. It changes everything that reads night together: which phone alerts at night, the night look, "Last night" (Home, the AI card, the watch), who did what at night, and night sleep on Graphs. Not B (a second, report-only window) or C (leave it). |
| NJ1 | Which night jobs give a dot | **B) Feeds, nappy changes, wake-ups, pumping and settling to sleep** ("Fell asleep"). Not medicines or baths. |
| NJ2 | A Start feed that ends a sleep | **A) One dot**, the feed's: it is one trip out of bed. A Woke up tapped on its own keeps its own dot. |
| NJ3 | How to choose the tile's new look | **A) From side-by-side mockups**, by day and at 3am, with a busy night (`designs/night-jobs-20261204/round1.html`, outside the repo). |
| NJ4 | The look | **C) One bar a night, with numbers**: each night is one bar, split into each parent's share in their `*-mark` colour with the number inside, the night's total above it. Not A (letter dots two across) or B (a shape per job). A tap on a night still opens its list, with every job. |
| NJ5 | Tonight's column before night starts | **B) It appears when night starts.** The tile always shows the 7 nights that have begun; until night starts, the last column is last night. Not A (tonight's empty column all day). |
| NH2 | The limits | **A) As drawn**: night starts from 18:00 to 23:45 and ends from 04:00 to 10:00, in 15-minute steps. |

## Night hours (NH1)

**What exists already.** Night is the household setting `dayHours` (`Time/DayHours.swift`,
`DayHours.standard`, 07:00 to 21:00 day), a Setting record (`SettingKey.dayHours`) that every build
since Phase 0 reads, synced like the feed window. Everything that reads night reads it:
`reconcile` (night alerts and the rota), `Look` (the night look), `WhoDidIt` (Last night, the
nights' dots), `rhythmDays` (night sleep), `InsightFacts` and the cards' periods (the AI's "last
night"), `WatchState.dayHours` (the watch's look and page 4), `ReturnRule` (Home after 5 minutes
away at night) and `MediaRules` (a new first's quiet notice at night). Nothing writes 21:00 by hand.
**The acknowledgement rule is already in place for it**: `updateHouseholdSettings` marks any change
of `dayHours` as pending (`needsAcknowledgement`), so until the other phone has seen it, the phone
that made it alerts as if on duty all day and night, and Home shows "Waiting for Sam's phone". So
no alert rule changes, no schema change and no file-format change.

**What is new: the control.** Settings › Night rota gets two rows above "On tonight":

- "Night starts" 21:00 and "Night ends" 07:00. A tap opens a time wheel under the row, every 15
  minutes; a second tap closes it. Built as one column of times ("21:15") rather than the mockup's
  hours and minutes, so it can only offer the allowed times. Each turn of the wheel is one shared
  change under the acknowledgement rule; a time outside the limits (from an older build) stays on
  the wheel as it is.
- Limits (NH2 A), so a night always runs past midnight and "Last night" can show in the morning (Home's
  line and the card show from the night's end until 12:00, `WhoDidIt.lastNightUntil`): night starts
  from 18:00 to 23:45; night ends from 04:00 to 10:00.
- The footer: "Both phones use these hours: who is alerted at night, the night look, and what
  counts as last night. A change waits for Sam's phone to see it. Until then, this phone alerts as
  if it were on duty." It comes before the rota's own words. Changing it recounts past nights with
  the new hours (as "Who breastfeeds?" recounts who did what).
- The look line already reads the setting ("the night look from 21:00 to 07:00").

**When it changes in the middle of a night.** The period is read when each alert fires, so a change
takes effect at once: a later night start or earlier night end makes it day again now, and both
phones alert (more alerting). An earlier night start or later night end makes the change pending,
and the maker's phone alerts as on duty until the other phone has seen it (the existing rule). The
watch gets the new hours with the next state the phone sends.

**The AI.** The facts sheet's nights follow the setting, so a changed setting changes what the AI is
sent ("last night" is the new hours). No AI code changes for NH1. Cards already made keep their
words.

## A dot for every night job (NJ1, NJ2)

**The rule** (in `WhoDidIt`, `Insights/Shares.swift`, so the tile, the page, the spoken labels and
the Day view agree): a night's dots are, in time order, one for each

- feed started in the night (its "done by": the parent who breastfeeds for a breastfeed, otherwise
  who logged it, unless a parent chose; `ShareKind.nightFeeds` today),
- nappy logged in the night (its "done by"; `nightNappies`),
- pumping started in the night (its "done by"; new `nightPumping`),
- sleep started in the night, "settled" (its "done by"; new `nightSettled`),
- wake-up in the night (its "got up"; `gotUpAtNight`), **except** a wake-up whose sleep was ended by
  a feed starting at that moment (Start feed ends a running sleep): that trip is the feed's dot.

A copy logged on both phones counts once (the existing duplicate rules). Medicines and baths give no
dot. A night is the night hours above, named by its evening, as now. A running feed or pump gives
its dot from its start.

**The page** follows the same rule: the 7-day view's bars (its tile is now "Night jobs"); the Day
view's list (settling and pumping rows added); each night's spoken label ("Wednesday night, 9 jobs:
Sam 3, Alex 6"). The lines under the bars stay (Got up, Night feeds, Night nappies) and count the
same seven nights as the bars (`ShareRange.lastNights`). The 4-week and All views keep those three
lines as they were (decided while building: a "Night jobs" line there would repeat the bars' count
with no bars to tie it to). "Got up" still counts every wake-up, including those ended by a feed:
it answers "who got up", the bars answer "who did the jobs". Home's "Last night" line and the AI's
facts keep their own kinds (`ShareKind.morningLine`) and do not change.

**The look** (NJ4 C): on the tile and on the page's 7-day view, each night is one bar, as tall as
its number of jobs (the busiest night of the seven fills the column), split into the parents'
shares in their `*-mark` colours with 2 pt between the parts, the owner of the household at the
bottom on both phones (as the "Who did what" bars put them on the left), each part's number inside
it in `on-parent-mark` when it fits, and the night's total above the bar. A night with no jobs shows
"0" over an empty base line. VoiceOver reads each night as one sentence: "Monday night, 16 jobs:
Sam 7, Alex 9". At the largest text sizes the nights become a list, as now.

**Which nights** (NJ5 B): the last column is the latest night that has begun: tonight from the
night's start, last night until then. So at 14:00 on a Friday the columns run Friday to Thursday.

## Checks

- Core (`FeedingCore`, Linux and macOS): the night rule with custom hours (20:00 to 06:00, 23:30 to
  05:00) at midnight, at each boundary, across both clock changes, in a 30-minute zone and with the
  clock set back; the limits; a change of hours marked pending and the maker on duty; the dots: a
  feed that ended a sleep is one dot, a separate Woke up its own, a breastfeed logged by the other
  parent in the breastfeeder's colour, copies once, medicines and baths none, settling and pumping
  counted, a running feed counted.
- App tests and the tap tests: Settings' two wheels and the footer; the tile and page at the new
  look; the audit at the largest text size.
- **The model tests** (cards and Ask) before the upload: `Insights/` is an AI path.
- On the phones: change the hours on one phone, see "Waiting for … phone" there until the other
  phone opens, and the night look move.

## Codex's review (4 Dec 2026, gpt-6.2-sol, 170,816 tokens)

Seven findings on the built change. Fixed:

1. **A change confirmed before its setting arrived.** The note of a change and the setting it
   changed are separate records; the other phone confirmed on the note alone, so the phone that
   made the change could stop alerting as on duty while the other phone still had the old hours.
   It now confirms only once it is no longer on exactly the settings from before the change, unless
   the same parent changed them again after it (`acknowledgeChanges`). This makes the plan's own
   rule ("until the other phone confirms it has seen it") hold; it adds no new rule, and it only
   ever makes a phone alert for longer. It covers the feed window's changes too.
2. **A wake-up taken by the wrong feed.** The feed that ended a sleep is now found by the sleep's
   wake-up ID (`feedWakeID`), and by the moment only for endings saved before wake-up IDs. The
   wake-up stays a job unless that feed, or the copy it was folded into, is a job of the same night.
3. **The latest night for night hours inside one day** (02:00 to 07:00, from an older setting): at
   01:00 the latest night is the day before's.
4. **"Nothing logged" on 7 days** when the only entry was in the oldest night, a day before the
   seven calendar days: the page now shows when either has entries.
7. **A bar drawn taller than a busier night's** with a very busy night beside it: a bar's height now
   comes from its count alone, and the gaps come out of it only when each part keeps 3 pt.

Not changed:

- **A clock change at midnight** (Santiago's, with a 23:30 night start) makes 23:00 to 23:30 day
  again for half an hour, everywhere night is read, alerts included. UK clock changes are at 01:00
  and 02:00, always inside the night (18:00 at the earliest), so nothing here meets it.
- **Both phones changing the two rows at the same moment, offline:** the night hours are one record,
  so the later save wins, and the other phone's row shows the hours that won.
- **A pumping session logged on both phones** counts twice, as it already did on the Pumping line: a
  running pump shows on the other phone, so it is rarely logged twice.
- **The bars' tap width on the open Duo's two columns** is the same as the dots' was; the audit
  doesn't flag it.
