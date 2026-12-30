# Sync fixes: the wrong last feed, and six weak points (11 Dec 2026)

## What the parents saw

On one phone, History showed the last feed at its right time, and Home showed the same feed (the
same amounts) with an earlier start. The window and the alarms counted from Home's time, so they came
early. It looked like a feed that hadn't reached the phone. It was not: both screens read the same
entry.

## Why

The plan guards against a phone whose clock runs fast: a feed's start was never counted as later
than "when iCloud first got the entry, plus one minute". That is right for a start nobody touched.
But a parent can move a start **later** by hand (the editor, Change time), after the entry is in
iCloud. History shows `startedAt`; Home, the widgets, the watch and the alarms use
`Event.effectiveStart`, which threw the new start away. It happened on both phones, every time a
start was moved later by more than a minute after its first upload. The next feed hid it.

Reproduced in a test before the fix (`EffectiveStartTests`, `SyncChecksTests`).

## The parents' choice (Parent A, 11 Dec 2026)

**A: fix the wrong time, and the weak points below.** The others were B (the time only) and C
(change nothing). The fix makes an alarm ring later than before in this one case, which is why it
was asked first.

## The start the alarms count from now

`Event.effectiveStart` is the start the parent set, except where a clock ran fast. Each rule only
moves a start earlier:

1. **The phone that logged it was ahead of iCloud** (`createdAt` more than a minute after
   `serverCreatedAt`): the start moves back by as much as that phone was ahead.
2. **The start is later than the moment iCloud saved it**: it counts from that moment plus one
   minute, as nothing can start after it was saved. iCloud's save time for a start is
   `Event.savedStart`, kept on the phone only (from `CKRecord.modificationDate`; no schema change).
   It belongs to one start: a start changed on this phone has none until it is uploaded. A later
   save that changed only the details keeps the earlier time, so it can't loosen the limit.
3. It is never later than now.

`reconcile` still reads only unencrypted top-level fields and this phone's own copy of iCloud's times.

Known limits, both only with a clock a parent set wrong by hand (iPhones set their own):
- A start moved "to now" on a phone whose clock is fast, with no signal, and uploaded later than
  the time that clock said: iCloud's times can't show it (Codex review, 1). A feed logged that way
  had the same gap before this change.
- A phone that first sees an entry after **both** such a move and a later change of its details
  knows only the later save.

An entry already in the file when the app is updated has no `savedStart`; rule 1 still covers it.

## The weak points

Found by reading the code on 11 Dec 2026; none was seen to happen.

| | Before | Now |
|---|---|---|
| 1. Low Power Mode | Apple may hold back its "something changed" message | The app can't change that; 2 helps while the app is open |
| 2. App left open | It looked for changes only when opened or told | It looks every minute while on screen (`checkIsDue`), in the household's database only |
| 3. iCloud check failed once | No more fetches until the app was closed | The account is asked again at each fetch until it says yes |
| 4. The phone that joined | Its own (empty) database came first, and its failure skipped the shared one | The household's database first (`fetchOrder`); one failure doesn't stop the other, unless the phone is offline |
| 5. Bad signal | An entry whose send failed waited for iCloud's own time | It is sent again after every fetch that works (`sendWhatStillWaits`) |
| 5b. A send stopped by leaving the app | Counted as refused: a false "Couldn't save a change", and the entry held back | Counted as "the engine sends it again", as Apple's sample does (`engineTriesAgain`) |
| 6. No record of sync in the real app | Nothing to look at afterwards | A small log on the phone (`SyncLog.note`) |

What the check every minute leaves alone:
- **The AI cards.** They look again after `lastNewsAt`, which a check that brought nothing doesn't
  change, so an open app doesn't ask for a card each minute.
- **Photos.** A check neither stops a photo or video coming down nor starts a photo run
  (`quietFetches`), unless it brought something or iCloud had just come back.
- **The alarms and the watch.** A fetch moves the sync engine's own place, which is now kept without
  setting the alarms again (`HouseholdStore.keepSyncState`).
- **Entries iCloud refused** are tried again when the app is opened, not each minute.
- **The banner.** A minute's check speaks only of no internet or no iCloud account.

## Codex's review (`gpt-6.2-sol`, high effort, 11 Dec 2026: 8 findings)

Fixed: an overlapping check could pass for the AI's own fetch, so an off just made on the other
phone might be missed (3: `fetchNow` gives its own answer); a slow second database held up the
next check and the sending (4); waits counted on the phone's clock, which a parent can set back (5);
photos not started again once iCloud was back (6); a check every 5 minutes could stop a slow video
each time (7). Written down: the clock limit above (1).

A second round (6 findings), all fixed: the start that wins a merge keeps its own limit (1); the
parent's iCloud ID is asked for again if only that failed (2); a wait asked by the other database no
longer pauses the check every minute (3); a check every minute can end the wait after a lost file
(4); a fetch that finds the household gone no longer counts as read (5); and an older one, the
"storage is full" message goes once a save works again (6).

Not changed:
- **An offline correction to an earlier start** (2, there before this work): left out of build 24,
  and built after it ("A correction that waits to be sent", below).
- **A failed AI card tried again when any entry arrives** (8): as before this work, and held by the
  cards' own limit of calls. The checks bring no more entries than the pushes did.

## A correction that waits to be sent (Parent A's choice A, 11 Dec 2026, after build 24)

**The gap.** At night, the parent who is *not* on duty moves the last feed to an **earlier** time,
or deletes it, with no signal. Their phone left the main alarm to the phone on duty, which hadn't
heard and still counted from the later start. The first alarm at the right time was the backup, 30
minutes after the window closed. The other choice (B) was to leave it.

**The rule** (`FeedCorrection.swift`, `reconcile`'s `corrections`). While iCloud may still hold a
later start for the last feed than this phone does, this phone alerts as if on duty, in its own
parent's style. It ends when iCloud has the change. It only ever adds alerts.

- **What iCloud may hold** is kept beside the waiting change (`StoredEvent.feedInICloud`, on this
  phone only). It is the copy before the first change that waits. If a waiting entry may have gone
  out with its answer lost (past its undo window), the later of the two starts counts. When iCloud's
  own copy arrives, that one counts.
- **A minute's grace.** With a signal a change is sent in a second or two. So an alert that only
  this rule asks for, and whose time the change moved into the past, goes off one minute after the
  change, not at once. An alert still to come keeps its own time. Only the strongest one is moved;
  and none if the phone on duty had already rung by then, or if the backup is due in that minute or
  before it: the backup must never wait for another alarm.
- **A move of under a minute** is left out.
- **Nothing changes** for the phone on duty, by day, on a "Both phones tonight" night, or for a
  start moved later, a new feed, or an older feed.
- **Home says so** once the change has waited a minute, if this phone's next alert falls in a night
  the other parent has (`correctionRings`): "Your change to the last feed hasn't been sent yet. Until it is, this phone alerts as if on duty." (on
  the open Duo's card: "Last change not sent").

Tests: `FeedCorrectionTests` (core), `FeedCorrectionAlertTests` (the app's own plan of alerts). To
see Home's words: `-sampleData YES -sampleCorrection YES`, at an hour when the alert falls at night.

**Codex's review** (`gpt-6.2-sol`, high effort, 11 findings). Fixed: the backup could wait up to a
minute for a moved follow-up (1); an alert a few seconds away was held back for the minute (2); a
change to an older feed, or a change of who is on duty, could ring the same close again (4, 5); a
clock set back kept moving the alert (6); a note written during the send kept the rule going (7); a
correction made by a merge wasn't in the file before its alarm was set (8); Home's words followed
tonight's rota, not the alerts (11). Known limits, each with the backup still there:
- The app stopped in the third of a second between saving the change and setting its alarms, and
  opened again only after the moved alert's minute (3).
- A correction already waiting, unsent, when the app is updated to this build (9).
- Undo of a new feed while it is being sent, on a phone whose clock jumps back at that moment (10,
  there before this work).

**A second round** (8 findings). Fixed: a tap on the watch that reached the phone late had used up its
minute, so the moved alert was missed (2: the minute starts when the tap arrives,
`correctionsArrived`); an alert due in the moment of the save was missed (3); a corrected start then
moved a little later rang the passed alert again (5: only a move to an earlier time starts the
minute); the end of a correction is saved at once too (7). Known limits, each an alert too many, under
a minute late, or a missing line on Home, and each needing two things in the same moment:
- The other parent takes the night in the same pass as the correction: a main alarm caught up then
  can go off a minute later (1), or the same close can ring twice (4).
- A note saved while a delete is being sent keeps this phone alerting until the note is sent (6).
- Home says nothing when the only alert the rule adds at night is the gentle "window opens" nudge (8).

## An older copy (30 Dec 2026)

A fetch reads iCloud at one moment and hands over what it read a little later. An entry this phone
saved in between was then put back to how it was before, until the next fetch. Now an entry or
setting whose copy from iCloud is older than the one this phone already has, by iCloud's own times
(`CKRecord.modificationDate`) and by more than a second, is left out (`RecordMapping.isOlder`). In
doubt it is taken: an older copy is put right by the next fetch, but a newer one left out would never
come again. Codex's review added three rules. Only two copies of one record compare (the same record
ID and iCloud creation time), as a setting has a fixed name that another household's has too. What an
older copy says of when a feed's start was first saved is still kept (`noteOlderCopy`), as the alarms'
limit on a fast clock's start comes from it. And the copy that comes with a refused save is left
out the same way, and a change still waiting goes again on top of the newer copy; the second such
answer running is taken, so a save never goes round for ever. The log says
how many a fetch left out. Found while looking for a pump's lost amounts (`20-live-pumping.md`,
"Amounts that disappeared"); not seen on a phone.

## The log

`Library/Caches/sync-log.txt` in the App Group, the last 600 lines, on the phone only. In the real
app it holds times, how many records went each way, and error numbers. Never a record's name or
kind, a person, or anything about a feed. To read it, with the phone on the same Wi-Fi and unlocked:

```
xcrun devicectl device copy from --device <id> --domain-type appGroupDataContainer \
  --domain-identifier group.com.tracker.feeding \
  --source Library/Caches/sync-log.txt --destination sync-log.txt
```

## Both phones on the same day

An older build still uses the old limit. A phone left on it only rings early, never late.

## Still to check on the phones

- A start moved later shows the same time on Home and in History, on both phones and the watch.
- With both apps open, a feed logged on one shows on the other within about a minute, also in Low
  Power Mode.
- The log can be copied off both phones.
- A correction in Airplane Mode at night, on the phone that is not on duty: its main alarm rings,
  and goes again once the phone is back online.
