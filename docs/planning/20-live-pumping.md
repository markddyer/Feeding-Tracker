# Live pumping (30 Nov 2026)

Parent B found pumping hard to log: the Pumping button opened the form for a pump already over,
set to have started 30 minutes before the tap and ended 10 minutes before it. Parent A asked for
pumping to work like a feed: Pumping asks Left, Right or Both, and the pump starts at that moment.

## Decisions (Parent A, 30 Nov 2026, all the recommended answers)

| # | Question | Answer |
|---|---|---|
| PU1 | A pump already over | **A**: under Left, Right and Both, "Earlier pump…" opens the form, now set to end at the tap and start 20 minutes before it (no longer 30 to 10 minutes before). |
| PU2 | What Finish asks | **A**: each side's amount: one wheel for Left or Right, two side by side for Both; "Later" saves the pump with no amounts, to add them when editing. |
| PU3 | Where a running pump shows | **A**: a card at the top of Home on both phones: who is pumping, the side, the time running, Left / Right / Both to change side, Finish and Stop · discard. Start feed still works under it, so a bottle can be given while a parent pumps. |
| PU4 | The watch | **A**: the same in the same build. On the watch, Pumping asks Left, Right or Both and starts the pump; the running pump shows on the watch with Finish (each side's amount) and Stop · discard. The watch's "pumping just done" tap is kept as "Earlier", now ending at the tap. |

## How it works

- **The data** (`FeedingCore`, `Store/Pumping.swift`): a running pump is a `pump` event with no
  end, as a running feed is a `feed` with no end. `startPump`, `setPumpSide`, `finishPump` (with
  each side's amount, or none) and `delete` (Stop · discard); `pumpsInProgress` lists them. No
  schema or payload change: `PumpDetails` already holds the side and each side's amount.
- **Counting**: a pump counts once it is finished. Until then it is left out of the 24-hour
  summary, the graphs and their pages, and the AI's facts (a running pump has no amount yet, and
  must not be read as "a pump with no amount"). These are AI parts, so the model tests must pass
  before this goes to TestFlight.
- **The watch** (`Watch/WatchActions.swift`, `WatchState.swift`): new taps `startPump`,
  `pumpSide`, `finishPump` and `discardPump`, behind the capability `runningPump`, so an older
  phone shows the watch only the old screen; the phone sends its running pumps in `WatchState.pumps`.
- **Older builds**: both phones update the same day (FP9). An older build reading a running pump
  shows a pump with no end; nothing in it ends or changes a pump by itself.
- **"Running"** means a pump with no end that started less than 12 hours ago
  (`Event.isRunningPump(at:)`, `pumpRunsAtMost`). The old form could save a pump with "Finished"
  off; such an old one never shows as running and is still counted, as before.

## What was built (30 Nov 2026)

- **Phone** (`App/Home/PumpControls.swift`): `PumpingMenu` in place of the Pumping button (Start
  now: Left, Right, Both; "Earlier pump…"; "Finish pumping" while this parent's pump runs), also
  beside "Finish for Sam" while the other parent's feed runs, so a pump can start then.
  `PumpCard` at the top of Home (in `HomeTopLines`, so also at the top of the open Duo's right
  page), on `pump-tint`: the drops, "Pumping" or "Sam is pumping", the time running, Left / Right /
  Both (the side being pumped fills with `pump`, as a feed's side with `breast`), Stop · discard
  (asks "Remove this pump?") and Finish (soft: coral stays for Start feed). `PumpFinishSheet`:
  "How much did you pump?", a wheel per side used (starting at the last pump's amounts, "Not set"
  at its top), Later and Save; the Undo card says "Pumped 110 ml" or "Pumping finished", and its
  Undo makes the pump run again. "Earlier pump…" opens the form titled "Earlier pump", ending now.
  History and Recent say "Pumping now" and ", running" for a running pump.
- **Watch** (`Watch/App/WatchPumping.swift`): page 1's Pumping tile (its drops in the pump colour
  while this parent's pump runs) opens Start pumping (Left, Right, Both; Earlier; Not now), then
  the running pump (time and Finish, Left / Right / Both, Stop · discard, Back), then Finish's
  amounts on the Digital Crown (Left then Right for Both; "Later" leaves an amount out), and a
  Logged card. A phone without `runningPump` keeps the old screen.

## A pump during this parent's own feed (15 Dec 2026)

Parent B could not start a pump while a feed of their own ran (pumping one side while feeding on
the other, or while a bottle is given): Pumping showed with no feed running, or beside "Finish for
Sam" during the other parent's feed, but not during this parent's. The data always allowed it
(`startPump` and the watch's `startPump` tap never looked at feeds); only the button was missing.

- **Phone** (`FeedControls.duringFeed`): `PumpingMenu` with `sideButton: true` is the fourth side
  button, after Left, Right and Bottle (`SideButtonLabel`, the side buttons' look). On a bottle-only
  phone's bottle feed, which has no side buttons, and at the accessibility text sizes, it is a row
  of its own. The pump's card sits at the top of Home over the feed, and the menu's "Finish
  pumping" finishes it, as before.
- **Watch** (`WatchRunningPage`): a short Pumping tile (`WatchPumpingTile`, also page 1's) beside
  Stop · discard, which is as tall as it; it opens Start pumping, or the running pump, and Back
  returns to the feed. It fits on 42 mm and the Ultra 4 (checked in the simulators).
- **Tests**: `PumpingFlowTests.testAPumpStartsDuringMyOwnFeed` starts Both during this parent's
  feed and checks the card, "Feeding now" and the feed's Finish.

## Outside review (30 Nov 2026)

Codex had reached its usage limit (until 2 Dec 2026 14:41), so a Claude reviewer stood in (about
241,000 tokens): no high-severity faults, and nothing that could make an alert later. Fixed:
1. A pump with no amount (running, or finished with "Later") showed "Pumped 0 ml" in History and
   Recent: it now reads "Pumping".
2. The older tap test `StartFeedMenuFlowTests.testPumpingOpensItsForm` looked for the old button:
   it now opens the menu and "Earlier pump…".
3. A side change from one phone (or its Undo) could wipe the amounts the other phone's Finish gave,
   as the side and amounts merge as one field: the merge now keeps a finished pump's amounts
   whichever stamp is later, and a side change's Undo does nothing once the pump has ended.
4. The card named whoever started the pump: it now names the pumping parent by the rule "Who did
   what" uses (`pumper`: "Who breastfeeds?", a stored "done by", else who started it), and that
   parent's menu and watch offer its Finish.
5. A watch tap for a pump the phone no longer had waited for up to a day: the watch's side,
   Finish and discard now name their start tap (`after`), and one that names none is turned down.
6. On the watch, a pump finished on the phone turned the running page into Start, where a side tap
   would start a new pump: it now says "This pump was finished on the iPhone" with Done.
7. The AI's facts decided "running" at the end of yesterday, the Graphs tab at the real time: both
   use the real time (`graphDays(runningAt:)`).
8. The form's "Finished" switch left a running pump without an end: turning it on ends it now.
9. On the other parent's phone, Finish asks "How much did Sam pump?" with the wheels at "Not set",
   so a quick Save never puts guessed amounts over the pumping parent's own.
10. The menu's "Finish pumping" now shows the Undo card, as the card's Finish does.
11. The whole-log spreadsheet says "still running" for a running pump.
12. Tests added for each (below).

## Tests

- `FeedingCore/Tests/FeedingCoreTests/PumpingTests.swift` (16): start, side, finish with each
  side's amount or none, the wheels' range, discard, an end never before the start, an old pump
  with no end not running and still counted, a running pump left out of the counts and counted
  once finished, the alerts unchanged by a running pump, the wheels' start, and the watch's taps
  (applied once, waiting only after their start tap, refused for a pump that is gone, refused or
  unchanged after Finish), their capability, `WatchState.pumps` and the watch's own copy, a side
  change never wiping a Finish's amounts in the merge (both ways round), the pumper being the
  parent who breastfeeds, and the spreadsheet's "still running". `InsightFactsTests` checks a
  pump running across midnight is left out of yesterday until it no longer counts as running;
  `AppTests/HomeTextTests` that a pump with no amount reads "Pumping". Older tests now give their pumps an end, as every
  logged pump has, and the watch's "pumping just done" runs the 20 minutes up to the tap.
- `UITests/PumpingFlowTests` (5, the `FeedingDevAudit` scheme): start Both, change to Right,
  Finish asks the right side only, Save; Later; Stop · discard; "Earlier pump…" ending now; the
  other parent's pump with Pumping beside "Finish for Sam". The audit's `testPumping` covers the
  card (both phones), and Finish, by day, at night and at the largest text.
- Feeding Dev: `-samplePumpRunning both` (or `left`, `right`, or `other` for the other parent's),
  `-openScreen pumpFinish`; the watch: `-sampleWatch pumping`, `-watchScreen pump` (Start, or the
  running pump), `pumpFinish`, `pumpEarlier`.

## The total of both sides (18 Dec 2026)

Parent A asked for the total of a pump on both sides, not only the left and right amounts (choice A:
where the amounts are entered). History, Home's Today line, the card after Finish, the Pumped graph
and the spreadsheet's "Pumped" column already showed it.

- **Phone Finish** (`PumpFinishSheet`): "Total 110 ml" under the two wheels, changing as they turn;
  Save's VoiceOver label ends "110 millilitres in all" (`PumpText.total`, `PumpText.spokenSave`).
- **The form** (`EventEditor.pumpSection`): a "Total" row under Left and Right.
- **Watch** (`WatchFinishPumpScreen`, `WatchAmountPicker.adding`): the right side's screen reads
  "Right side", then "Total 110 ml" on its own line, each short enough for one line at the largest
  text on 42 mm; it fits on
  42 mm and the Ultra 4 (`-sampleWatch pumping -watchScreen pumpFinishRight`). A left side left for
  later adds nothing. If the side changes on the iPhone while it is open, it starts again with the
  new side, so no amount goes to the wrong side. A pump logged afterwards (Earlier, `WatchPumpScreen`)
  shows the total the same way.
- Only for Both: one side's wheel is its own total. A side left "Not set" adds nothing, as in History.
- **Tests**: `HomeTextTests.aPumpOnBothSidesShowsItsTotal`, and `PumpingFlowTests` checks the line.
- **Codex's review** (`gpt-6.2-sol`, high effort, 5 findings, all on the watch). Fixed: the real
  watch app didn't build (the made-up screen named a Feeding Dev part); a side changed on the iPhone
  could save the right amount as the left; a left side left for later hid the total; the line could
  run past two lines at the largest text on 42 mm. Left as before: the pump's Finish screen has only
  Save and Later, as it had when a pump ran with no feed.
- **Second round** (Sol and Astra on the same diff, to compare them; Parent A then chose Sol for
  every review). Fixed: a pump logged afterwards on the watch (Earlier) had no total. Left for later,
  each rare: the iPhone's side change that reaches the watch only after its Save drops the right
  amount (`finishPump` keeps only the current side's amounts); the iPhone's Finish sheet, opened
  from a running feed, closes if that feed is finished on another device meanwhile (the pump runs on,
  with Finish on its card); "Pumping" may be cut at the largest text sizes on a 42 mm watch (the
  short tile's words shrink to 60 % only, as for the other short tiles); and a pump started on the
  watch of the parent who doesn't breastfeed, with "Who breastfeeds?" set to the other parent,
  belongs to that parent (`pumper`), so the first watch shows "This pump was finished on the iPhone"
  while it runs.

