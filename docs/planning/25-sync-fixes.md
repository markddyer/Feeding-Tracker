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
- **An offline correction to an earlier start** (2, there before this work): the off-duty phone
  that makes it gives the main alarm to the on-duty phone, which doesn't know yet. The first alarm
  is then the backup, 30 minutes later, on the phone that made the change. In `TODOS.md`.
- **A failed AI card tried again when any entry arrives** (8): as before this work, and held by the
  cards' own limit of calls. The checks bring no more entries than the pushes did.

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
