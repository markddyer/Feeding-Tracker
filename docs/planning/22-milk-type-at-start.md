# The feed's type at the start (3 Dec 2026)

Parent A asked (2 Dec 2026): Start feed should ask the feeding type (breast, formula or expressed
milk) when the feed starts. Until now a phone set to "breast and bottle" started a feed with
nothing chosen ("Now"), and the side or bottle was tapped once it ran (Left, Right, Bottle). A
bottle-only phone already lists the milks under "Now" (design 4B) and asks the made-up amount
before the start (`21-made-up-at-start.md`, MU1 B).

## Decisions (Parent A, 2 Dec 2026)

| # | Question | Answer |
|---|---|---|
| MT1 | What "Breast" does | **A) It asks the side too**: the menu lists "Left breast" and "Right breast", the side the app suggests next marked "Next". The feed starts on that side; changing side and adding a bottle during the feed stay as they are. |
| MT2 | The watch and Siri | **A) Phone, watch and Siri together**, in the same build. Siri asks "Breast, formula or expressed milk?". The Lock Screen and Control Center buttons can't ask, so they start at once, as before. |

## How it works

- **The phone** (a "breast and bottle" phone): Start feed's "Now" section lists Left breast,
  Right breast, Expressed milk and Formula, under a "Now" heading, then Just finished and Earlier
  as before. The suggested side (`facts.nextSide`, the same as the hero's "Next ◐ Left") has
  "Next" under its name. A side starts the feed on that side at once (`startFeed(side:)`, as a
  tap on Left just after "Now" did). A milk opens the made-up wheel (`MadeUpStartPanel`) and the
  feed starts at its Start, as on a bottle-only phone. The order never moves, so a sleepy thumb
  learns it. A bottle-only phone is unchanged (Expressed milk, Formula, "Breastfeed (Sam)").
  Just finished and Earlier are over already and keep asking afterwards ("Add to this feed", the
  form).
- **Who did it** is as before: a breastfeed started on either phone is saved the way "Now" then
  Left saved it (logged by this parent; "who did it" works it out from "Who breastfeeds?").
- **The watch**: Start on page 1 and the watch face's Start feed now ask on every watch
  (`WatchState.faceStart` is `askMilk` whenever no feed runs). A "breast and bottle" watch shows
  "Start a feed" with Left and Right, then Expressed and Formula, in two rows of two, "next" under
  the suggested side, "Feed from 05:12" above them and "Not now" below (the same page a
  bottle-only watch has, with its three). A side goes to the phone in one message, the start with
  its side (`WatchCommand.start(… side:)`), to a phone that says it understands it (capability
  `sideAtStart`); an older phone gets the start and then the side, the two taps "Start" and
  "Left" made before. A milk opens the made-up amount screen, as on a bottle-only watch. The
  watch face's Start feed clears whatever screen was open (Pumping, the Feed finished card and
  the rest), so the question is never hidden. The double tap presses the same kind as the last
  feed: its next side after a breastfeed (one with sides, or a "Breastfeed (Sam)" with none), its
  milk after a bottle; with no feed yet, a breast-and-bottle watch's double tap does nothing
  (never a choice nobody made before; Parent A, 21 Nov 2026). VoiceOver says a bottle starts once
  its amount is chosen.
- **Siri** (`StartFeedIntent` on the phone, `WatchStartFeedIntent` on the watch): with no milk
  named, a "breast and bottle" phone or watch asks "Breast, formula or expressed milk?"
  (`FeedStartChoice`; "left" or "right" answer it at once). "Breast" then asks "Left or right? Left
  is next." A milk asks the made-up amount, as before. Going quiet or Cancel still starts the feed
  with nothing chosen, as "Start a feed" was said: nothing said is lost (`15-hands-free-siri.md`).
  A bottle-only phone still asks "Formula or expressed milk?". Siri says the side back: "Left
  breast started at 03:10." A breastfeed, or a feed with nothing chosen, starts at the moment
  "Start a feed" was said, not after the questions, so its alerts never move later; a bottle
  starts once its amount is in (MU1 B). A saved Shortcut's Feed comes first: a milk there wins
  over a Side left from an earlier "Breast". The Lock Screen widget's buttons never ask, even one
  drawn before the phone became bottle-only. The Shortcuts editor shows Side for every feed; it
  is ignored for a milk.
- **The data**: nothing new is stored. A side at the start is a `BreastSegment` from the feed's
  start, as "Left" tapped at once made. `quickStartFeed(… side:)` (`Store/MadeUpAtStart.swift`)
  starts Siri's feed on its side. The AI parts are unchanged, so no model tests are needed.

## Codex's review (3 Dec 2026, gpt-6.2-sol, 153,721 tokens)

Eight findings, all fixed:

1. Siri saved the start after its questions, moving the alerts later: a breastfeed now starts
   when "Start a feed" was said (phone and watch). A feed the other phone logs during the
   questions is still turned down ("already running") or shown as logged on both phones.
2. The watch face's Start could leave the question hidden under another screen: it now clears them.
3. The watch's side could be lost if the start and the side arrived out of order: one message now
   carries both (`sideAtStart`); older phones get the two taps as before.
4. A Lock Screen button drawn before the phone became bottle-only could ask and fail: a button
   never asks.
5. A saved Shortcut could log the wrong kind: its Feed is read first, and a milk wins.
6. The double tap could pick a kind the last feed didn't use: "Breastfeed (Sam)" counts as a
   breastfeed, and with no feed yet it does nothing.
7. VoiceOver gave a bottle the wrong start time: it now says the feed starts after the amount.
8. A test could pass when the start failed: it now records a failure, and new tests cover the
   one-message start and an older phone reading it.

## Checks

- Core: `WatchStateTests` (every watch asks; the double tap follows the last feed; a start then
  its side ends the sleep and runs that side; the one-message start, its trip, and an older
  phone reading it), `MadeUpAtStartTests` (Siri's start on a side).
- Tap tests: `StartFeedMenuFlowTests` (the list, a side, a milk's wheel), `MadeUpAtStartFlowTests`.
- The watch's page on 42 and 49 mm, day and night (`-sampleWatch startChoice`), and the link in
  paired simulators (`-watchSendTest startRight`: the phone shows the feed on the right and the
  baby awake). Siri can't be driven by a test: "Start a feed" is checked on the Duo and the Ultra 4.
