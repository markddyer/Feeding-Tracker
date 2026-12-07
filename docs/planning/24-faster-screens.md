# Faster screens: each entry unpacked once (7 Dec 2026)

## What the parents saw

Logging had become slow and laggy: entering details and turning the scroll wheels stuttered, and
it got worse as the log grew.

## Why

Each entry's details are kept packed (the encrypted `payload`, JSON inside). Every screen redraw
unpacked every entry in the log again, from the first day, 3 to 4 times per redraw: once for the
list the screens show, once for the copies logged on both phones (twice: feeds, then the care
kinds), once for the feed in progress. Home redraws after every tap, every 20 seconds (three
`TimelineView`s on the open Duo), and on every change from the other phone or the watch, and it
does so under an open form too. The main thread does this work and also moves the wheels, so the
wheels jumped. The check for entries logged on both phones also compared every entry with every
later one (it grew with the square of the log). And every change wrote the whole file on the main
thread.

Measured before the change (a made-up log of about 27 entries a day; `SpeedCheckTests`):

| | 4 weeks (756 entries) | 8 weeks (1,512) |
|---|---|---|
| Home's facts, Mac (release) | 32 ms | 75 ms |
| Home's facts, the Duo (test build) | 40 ms | 107 ms |
| Home's facts, simulator (test build) | 50 ms | 133 ms |
| Whole file written, Mac | 5 ms | 10 ms |

A smooth screen has 8 to 16 ms per frame.

## The decision

Parent A chose **A** on 7 Dec 2026, of:

- **A) Unpack once and keep the result** (chosen): the four parts below.
- B) Fix only Home's worst spots: about half the lag, back again as the log grows.
- C) Measure on the Duo first, change nothing yet.

## What changed

1. **Each entry keeps its unpacked details** (`PayloadMemo`, `Event.decodedPayload`). An `Event`
   holds a small shared box with the details unpacked the first time they are read. The box
   belongs to the bytes it was unpacked from: setting `payload` starts a new box, and a box shown
   other bytes unpacks them again, so kept details can never stand for other bytes. A lock lets
   the alerts and the screens read at once. `EventSnapshot(event:)` reads through it, so every
   rule in `FeedingCore` gets the kept details with no change of its own. The box is not in the
   file (explicit `CodingKeys`, the same 17 names as before), not in the CloudKit record, and not
   in `==` or the hash. The file's bytes for an event were checked to be identical before and
   after.
2. **Home works out what it shows once per change** (`HouseholdStore.visible(babyID:)`): the list
   the screens show is worked out the first time it is asked for after a change and kept until the
   next. Reading it reads `data`, so every screen that shows it still redraws on every change.
   Home's three fact builders (`HomeView`, `DayColumn`, `HomeFolds`), the graphs, "Bottles through
   the day", "For the health visitor", the watch's card and the feed panels use it. `HomeFacts`
   finds the feed in progress in that list, by the same rule as `HouseholdData.feedInProgress`.
3. **The check for copies logged on both phones** looks only at entries starting within the
   5-minute window after each one (the entries are in start order), instead of every later entry.
   Same pairs: a test compares it with the old way on 200 random logs.
4. **Most changes are written off the main thread** (`HouseholdFileWriter`): one write at a time,
   in order; when changes come faster than writes, only the newest waiting one is written, as it
   holds the others. Each write asks iOS for background time (`BackgroundTask`, given back when
   the write is done or when iOS ends it), so a change made as the phone locks, or by Siri with the
   app closed, is still written. **A change the alarms read is written before the change returns**
   (`HouseholdData.mustBeSavedAtOnce`, in `FeedingCore/Sources/FeedingCore/Store/SaveAtOnce.swift`):
   a feed added, put back, deleted or discarded, made another kind or moved to another baby; a
   feed's start moved either way (its own time, or the server's); and any setting, the rota, the
   night claims, the "seen it" answers and the members. `changeChecked` (the journal's Save, the watch's taps, and now
   "seen it") also waits for the file, after any write under way, so its "saved" stays true. The
   widgets and Siri's medicine list read the file, so they are told to read it again only once it
   holds the change (`HouseholdStore.onSaved`), in the order of the saves; Siri's actions and the
   widgets' buttons wait for the file before they return (`HouseholdStore.saved()`).

Nothing changed in the file's format, the CloudKit schema, sync, or `reconcile` (it reads only the
top-level fields, as before).

**The one new risk:** between a tap and its write (a few milliseconds), a crash of the app would
lose that tap from the file; before, it was written before anything else ran. Only a change the
alarms never read is written this way: a feed's end or details, and every other kind of entry
(nappies, sleeps, pumps, medicines, firsts' details). Every change the alarms read is written at
once, as before.

## Codex's review of the change (7 Dec 2026)

`gpt-6.2-sol`, high effort, 168,142 tokens. Parts 1 to 3 checked out. It found five problems in
part 4, the background write, and Parent A chose **B) Keep part 4, fix all 5**, of:

- A) Save as before (recommended then): part 4 taken out, so no new risk to the alarms; each tap
  waits about 5 ms for its save, growing slowly with the log.
- **B) Keep part 4, fix all 5** (chosen): feed changes and "seen it" wait for their save again;
  other taps save in the background. More code and more tests; about 5 ms saved on the other taps.

| # | What Codex found | The fix |
|---|---|---|
| 1 | A feed's Stop · discard, delete or earlier start could be lost before its write; after a restart, the alarms would count from the old, later start. | `mustBeSavedAtOnce`: those changes are written before `change` returns. |
| 2 | "Seen it" for the other phone's rota or settings change could be sent before this phone's file held it; a restart could take this phone back to the old rota after the other phone stopped alerting. | The `Reconciler` saves "seen it" with `changeChecked`: sent only once the file holds it; the received change is a setting, so it was written at once before that. |
| 3 | An older write's answer could reach the main thread after a newer change written at once, and leave the widgets thinking the file held the older one, so a later reload was skipped. | Each save has a number (`revision`); `publish` drops an answer older than the last one told. |
| 4 | The background time had no end when iOS ran out of it, so iOS could stop the app. | The `BackgroundTask` helper from sync: given back on either. |
| 5 | A widget's button or Siri action could return before the write, and the widget redraw from the old file. | `QuickFeedRunner.settle` and `settleSoon` wait for `store.saved()` first. |

### Codex's second review (7 Dec 2026)

`gpt-6.2-sol`, high effort, 111,870 tokens, on the five fixes. Fixes 1 to 5 checked out, with no
deadlock in the writer. It found:

- **A lost new feed can delay an alarm too** (the first feed: no alarm at all; a later feed can
  move an alarm across the night's start, from a phone's own alarm to the later backup). Fixed:
  `mustBeSavedAtOnce` now writes at once any feed added or put back, and a start moved either way.
  Only a feed's end and details, and other kinds of entry, are written in the background.
- **An old failed write could show "Couldn't save" after a newer save had worked.** Fixed: a
  failure is shown only for a write newer than the last one that worked (`failed`).
- **The timing tests could pass by luck** with a fast writer. Fixed: a test switch slows the
  background writes (`slowBackgroundWritesForTests`), so only a write made at once is in time.
- Not changed, as before this work: a Siri action or widget button whose file write fails still
  says it is logged; the change is kept and goes to iCloud, and the parents are told the phone
  couldn't save (`problem`), as when the write was on the main thread.
- Found, older than this work: a rota change's note could be confirmed before the rota itself
  arrived (`acknowledgeChanges`; the note has no settings from before), so the other phone could
  stop its extra alerts while this one was still on the old rota. Parent A chose **A) Fix it in
  this build** (of A, B: fix it next, in its own build, recommended then; C: leave it). Fixed: a
  rota note counts as arrived only once this phone's rota was saved at or after the note's time,
  with 10 ms' leeway for the times' rounding through iCloud
  (`aRotaChangeIsConfirmedOnlyOnceTheRotaHasArrived`).

### Codex's third review (7 Dec 2026)

`gpt-6.2-sol`, high effort, 77,111 tokens, on the second round's fixes. The feed rule has no gap
left. It found:

- **The rota rule's leeway was a whole second**, so two rota changes by one parent within a second
  could let the first rota pass for the second. Fixed: 10 ms, still far more than iCloud's
  rounding (a millisecond at most).
- **The rota rule trusts the phones' clocks.** A clock minutes out could let an old rota pass, or
  leave a note unconfirmed until the next rota change. Not changed: iPhones set their clocks from
  the network, and an unconfirmed note only keeps the other phone alerting as if on duty (too
  much, never too little). Written in `acknowledgeChanges`.
- **A failed background write's message could stay after a newer background write worked.**
  Fixed: a newer write that works takes the message away (`failedRevision`).
- **The tests still raced the clock** (half a second). Fixed: a test hold
  (`holdBackgroundWritesForTests`) keeps background writes back until the test lets them go, so
  only a write made at once can reach the file.

Tests: `FasterScreensTests` (the rule, on Linux too) and `AppTests/BackgroundSaveTests.swift` (a
discard, a new feed and an earlier start in the file when the change returns, nappies in the
background and `saved()` waiting for them, the order of the widgets' saves, an old failure kept
quiet or taken away by a newer write that worked, a failed write kept and shown). With the order check or the at-once rule taken out, its
tests fail.

## Measured after

| | 4 weeks (756 entries) | 8 weeks (1,512) |
|---|---|---|
| Home's facts, Mac (release) | 2.2 ms | 4.4 ms |
| Home's facts, the Duo (test build) | 5.5 ms | 11.0 ms |
| Home's facts, the Duo (release, as TestFlight) | 1.2 ms | 2.8 ms |
| Home's facts, simulator (test build) | 7.1 ms | 14.3 ms |
| Home's facts with no change (the 20-second redraw), the Duo (release) | 0.3 ms | 0.7 ms |
| A nappy logged and written, the Duo (release; the tap no longer waits for the write) | 5.0 ms | 9.7 ms |

So on the Duo, Home's facts went from 40 to 5.5 ms at 4 weeks, and from 107 to 11 ms at 8 weeks,
both in the test build (about 7 and 10 times faster).

## Still linear

"Who did what" (`WhoDidIt`) is worked out from the whole log on each Home redraw (the "Last night"
line; Recent, and the open Duo's timeline), and when a form opens (`EventEditor`, `CareEditor`):
on the Duo in a release build, 2.0 ms at 4 weeks and 4.7 ms at 8 weeks a time (13.3 and 37.5 ms in
the test build), growing with the log. It runs on a redraw, not while a wheel turns. If the lag
comes back, keep it per change as the shown list is (it also depends on the time, for "Last
night").

## The speed check

`AppTests/SpeedCheckTests.swift`: a report to read, not a gate. It runs only when asked:

```
TEST_RUNNER_SPEED_CHECK=1 xcodebuild test -project Feeding.xcodeproj -scheme FeedingDev \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:FeedingAppTests/SpeedCheckTests
```

and prints `SPEED` lines. On a phone, use `-destination 'id=<device id>' -allowProvisioningUpdates`
(the phone unlocked; it installs Little Log Dev's test build). The numbers are a debug build's, so
the TestFlight app is faster; compare runs with each other.
