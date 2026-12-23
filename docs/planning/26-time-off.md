# Time off (23 Dec 2026)

Parent A's ask, 23 Dec 2026: "I'd like to add a feature which tracks time off we give each other. It's
important to us that we both have time off to have a break and indulge in hobbies … I want to make
sure it's not too one sided." A calendar both parents see, time off booked by the full day, the half
day or certain hours, a picture of who has had how much, and time off logged afterwards when it
happened ad hoc.

## Decisions (Parent A, 23 Dec 2026)

Chosen from mockups by day and at 3am (`designs/time-off-20261223/round1.html`, gstack design folder,
outside the repo).

| # | Question | Answer |
|---|---|---|
| TO1 | The calendar | **A) A month of little days.** Each day is a small box, the morning at its top and the evening at its bottom. Time off fills its part of the box in the parent's colour, with their initial: solid once it has started, an outline while it is only booked. A tap on a day shows what is on it under the month. It gets its own fifth tab, "Time off". Not B (a week of columns) or C (a list). |
| TO2 | Who had what | **B) One bar with a halfway mark.** Both parents share one bar; if they had the same, the colours meet at the mark. Hours per parent above it, what is still booked beside them, and "Difference 4h 30m" under it. This month, 3 months or All. Not A (two bars) or C (a line over the months). |
| TO3 | Telling the other phone | **B) Ask first**: the other parent taps Yes or Not then, and until then it says "Waiting". (Against the recommendation, A: book it and tell them.) |
| TO4 | How long a full day is | **B) 14 hours**: full day 07:00 to 21:00, morning 07:00 to 14:00, afternoon 14:00 to 21:00, so two halves make a full day. An evening uses Hours. (Against the recommendation, A: 10 hours.) |

## The rules

**What counts.** Only time that has happened counts as taken: time off going on now counts up to now.
What is agreed and still to come shows apart, as "booked". Waiting time counts as neither. Two entries
for one parent that overlap (both phones logged the same afternoon) count once. An entry over the end
of a month counts in each month for its own part, on the household's clock.

**Asking (TO3).**

| What is saved | Who saves it | What happens |
|---|---|---|
| Time off with any of it still to come | the parent who will be off | The other parent is asked. "Waiting" until they answer. |
| Time off with any of it still to come | the parent who will cover | Agreed at once: they have given it. The other parent is told. |
| Time off that is over | either | Logged at once, no question. |

- The other parent taps **Yes** (it is booked) or **Not then**. After "Not then" the parent who asked
  sees that, and can change the time (which asks again) or remove it; it is not drawn on the calendar.
- An answer belongs to the exact time asked for. If the parent who is off changes the day, the time or
  who is off, it is a new ask. A change of "What for?" is not. A change made by the parent who
  covers stays agreed. Saving the same time does not ask again: after "Not then" the form says "To
  ask again, change the day or the time."
- If the time passes with no answer, nobody is told off and nothing is counted: either parent can
  say **It happened** or **It didn't**.
- In a household with one parent there is nobody to ask, so it is booked.
- Either parent can change or remove any entry, as with the rest of the log. If the other parent
  removes agreed time off that is still to come, this phone says so.

**Fair words (R1 of `DESIGN.md`).** The two parents stand side by side in their own colours, in the
same order on both phones. Never "more", "less", "behind", "fair" or "owed", no red or green, no
winner. "Difference 4h 30m" is a plain fact.

**The alarms never change.** Time off never changes who is alerted, day or night: `reconcile` doesn't
read it. The form says so. (Hard rule: alert too much rather than too little. To pass a night over,
Home's Tonight has the ask that does.)

**Not used anywhere else.** Not in History, the spreadsheet, the health visitor summary, "Who did
what", or anything the AI sees.

**Not in this version** (in `TODOS.md`): several days at once, repeating time off, the iPhone's own
Calendar, the watch, Siri.

## How it is stored

Each entry is a `Setting` record, as the night asks are (`Rota/NightAsk.swift`), not an `Event`:

- `timeOff-<id>` (`TimeOff`): who is off, which part of the day, the real start and end, "What for?",
  who set the time and when, and whether it asks. A removed entry keeps its record, so the other phone
  hears of it.
- `timeOffRemoved-<id>-<when the time was set>` (`TimeOffRemoval`): that it was removed as it was set
  then, and by whom.
- `timeOffReply-<id>-<when the time was set>` (`TimeOffReply`): the other parent's answer to that
  exact time.

The later save of a record wins when both phones changed it with no signal. So a removal and each
answer have records of their own, for the exact time the entry had: new words typed on the other phone
never bring back a removed entry, an old answer never replaces a new one, and a new time set meanwhile
stands (Codex's review, 23 Dec 2026). For the same reason the form saves only what the parent changed,
over the entry as it is at that moment: the words, or the day, time and parent together.

Why not an `Event`: the alarms, History, the AI's facts and the spreadsheet all read events, and an
older build would read a kind it doesn't know. A setting an older build doesn't know is kept and
ignored. So there is no CloudKit schema change, no new payload version, and no AI part changes. The
words and times are inside the encrypted payload.

The start and end are stored as moments, so a later change of the full day's hours or the time zone
never recounts what was agreed.

The rules are in `FeedingCore/Sources/FeedingCore/Store/TimeOff.swift`; the balance, the calendar's
boxes and the clashes in `TimeOffCalendar.swift` beside it. Both are in `Store/` and not `Insights/`,
as that folder counts as an AI part.

**Both phones need this build.** An older build keeps the records and shows nothing, so an ask sent to
it gets no answer until it is updated.

## The screen

- **The tab** "Time off" (a calendar, Parent A's pick), with a badge while this parent has an ask to answer. Home stays as it is.
- **An ask** at the top: "Sam asked for time off · Sun 27 Dec · Full day" with **Not then** and **Yes**
  ("asked", Parent A's word, 23 Dec 2026).
- **The bar** (TO2), then **the month** (TO1) with arrows and "Back to today", then **the chosen day**'s list.
- **"Book time off"** ("Log time off" when the chosen day has passed), soft and pinned at the bottom,
  never coral (coral is Start feed). It opens the form on the chosen day.
- **The form**: who, which day, Full day / Morning / Afternoon / Hours, and "What for?" if they like.
  The same form for time to come and time gone by: the day decides. It says what Save will do ("Sam is
  asked first. It is booked when they say yes.", "This is over, so it counts as soon as you save it.")
  and if either parent is off then already. The button reads "Ask" when it asks, otherwise "Save".
- **Two more cards** at the top when they apply: "Sam said not then" (Change it, Remove) and "Did this
  happen?" (It happened, It didn't). Every answer, new entry and removal has the Undo card.
- **The open iPhone Duo**: the bar and the asks on the left, the month and the day on the right.
- At the largest text sizes the month gives way to a plain list of the month's days with time off.
- **VoiceOver**: each day is one button ("Sunday 27 December, Sam off, full day, booked").

**Notices** (ordinary notifications, each told once, quiet at night, none when Feeding Dev's alarms and
notices are off): the ask, the answer, time off given, and agreed time off removed by the other parent.
A tap opens the tab.

## Codex's review (23 Dec 2026)

12 findings, none about the alarms; 11 fixed the same day: the three on two phones at once (above), a
"Not then" asked again by a change of words, hours the spring clock change turns round, a Yes after the
time was over, a notice that failed to send, a removal not told after a move, an answer that arrives
after the time, where a tapped notice scrolls to, and the booking's state in the large-text list.
Not done: saving time off in the background. Every settings change is written at once because the
alarms read settings (`mustBeSavedAtOnce`); an exception there risks more than the few milliseconds it
saves.

A second round on the fixes: 8, of which 4 fixed (a removal now belongs to the time it removed, which
settles two; a late "Not then" keeps its card for the 24 hours it is told; the badge's last second).
Left as they are: a form saved over a move on the other phone keeps the whole time it shows, never a mix
of two; a parent can move an ask away and back to ask again; a notice withdrawn in the instant it is
sent; and a notice that failed to send waits for the next change (the card and badge are there anyway).
