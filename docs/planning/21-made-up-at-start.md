# The made-up amount at the start of a bottle feed (1 Dec 2026)

Parent A asked: when a bottle feed starts, the opening questions should ask how much was made up; at
Finish, the app should ask only how much is left. Until now both amounts were asked after Finish
("How much made up?", then "Any left in the bottle?", FP5 of `18-feeds-per-kilo.md`), and a running
feed never held a made-up amount (that doc's Codex review, 2, and the outside review of its build, 4).

## Decisions (Parent A, 1 Dec 2026)

| # | Question | Answer |
|---|---|---|
| MU1 | When the feed's clock starts | **B) Amount first, then the clock**: Start feed, Formula opens "How much formula made up?" on a wheel (at the last made-up amount); the feed starts when Start is tapped under it. Against the recommendation (A: the feed starts at the milk tap and the amount is asked on the running feed). |
| MU2 | What Finish asks when the made-up amount is known | **A) "Any left in the bottle?"**: "All gone" (one tap, all taken) or "Some left", which opens "How much left?" and Save. Today's second step. |
| MU3 | The watch and Siri | **A) Phone, watch and Siri together**, in the same build. |

Decision record: `68392450`.

## How it works

- **Where it asks.** Every start that can show a question asks the made-up amount for a bottle:
  Home's Start feed on a bottle-only phone (Formula, Expressed milk), a bottle added during a
  breastfeed (Bottle, then the milk), the watch's Start feed (page 1 and the watch face) and its
  Bottle during a feed, and Siri's "Start a feed" and "Add a bottle" to a running feed, on the phone
  and the watch. Cancel (the watch's Back) starts nothing. The Lock Screen widget's and Control
  Center's buttons can't ask: their feeds start at once, and Finish asks both amounts, as before.
  So does a feed whose amount Siri couldn't get (going quiet, Cancel, two noes, or a Shortcut or an
  older widget button that can't ask: the feed still starts, with no amount, as "Start a feed" was
  said; nothing said is lost, `15-hands-free-siri.md`), and Just finished and Earlier, which are
  over already.
- **The wheel waits 10 minutes** (`StartAmountQuestion`, as the watch face's milk question): left
  open longer, it goes and nothing starts, so a feed is never logged long after it began, which
  would move the alarms later. The watch's screen also goes when a feed starts or finishes
  elsewhere, as the phone's does.
- **Finish.** A bottle with a made-up amount and no amount taken starts at "Any left in the
  bottle?" on the phone's panel (as it already could), on the watch (`WatchMadeUpFlow` with its
  known amount) and in Siri ("120 ml made up. Was it all gone?"). The "Made up" row (the watch's
  Back) still changes the amount.
- **The data.** `Bottle.madeUpML` on a running feed: `startFeed(…, madeUp:)` and the watch's
  `start(…, madeUp:)` and `addBottle(…, madeUp:)`. `keepRunningFeedReadable` (which dropped a
  running feed's made-up amounts) is gone: every phone and watch app in the household reads version
  5 since build 15, and the parents update on the same day (FP9). The amount taken still comes only
  with "what was left", after Finish (`amounts` waits for the Finish, as before). Counts read the
  amount taken, so a running bottle counts nothing until Finish, as before.
- **The watch and an older phone.** The watch asks at the start only when its phone lists
  `madeUpAtStart` (`WatchCapability`); otherwise it starts the feed at once and asks both at Finish.
  An older phone reading a start or bottle with `madeUp` ignores it.
- **Siri.** `StartFeedIntent` gets "Made up (ml)" and "Asks the amount" (true by default; the Lock
  Screen widget's buttons pass false). After the milk, Siri asks "How much formula did you make up,
  in ml?", reads it back for a yes, then starts the feed. "Add a bottle" to a running feed asks it
  before saving the bottle.
- **The form.** A running feed's bottle with a made-up amount shows one "Made up" wheel; "Left"
  comes once the feed is finished. A running feed's bottle with none offers "Add how much was made
  up".
- **The AI parts are unchanged** (`FeedingCore/Sources/FeedingCore/Insights/` and the rest): the
  quick start with an amount is in `Store/MadeUpAtStart.swift`. No model tests are needed.

- **Older builds on the same day** (FP9): builds 15 to 17 drop a running feed's made-up amount when
  they save it (the old `keepRunningFeedReadable`), so a running feed edited in the form on the
  phone that hasn't updated loses it, and Finish asks both amounts. Nothing else changes; the
  parents update the same day.

## The watch's card after Finish (Parent A, 1 Dec 2026)

Trying it on the Ultra 4, Parent A found the screen after Finish odd: with nothing left to ask (a
bottle-only feed whose amounts were given), the "Add to this feed" page stayed only for its Undo,
titled "Which bottle?" with nothing to choose, and the feed's times in the smallest text. Asked
for bigger text and something more graphic, it is now a card in page 1's look: "Feed finished" as
the label, the bottles' amount as the big number ("120 ml"; a breastfeed's length, "20m", when no
bottle was measured), what it holds and its times under it ("Formula", "15:37 to 15:57"), Done as
the round button with the feed's mark (as the Logged card), and Undo as a wide button below. The page
with choices is unchanged. Feeding Dev: `-sampleWatch bottleOnly -sampleLastFeed bottle -watchScreen
addToFeed`.

## Outside review of the build (1 Dec 2026)

Codex had reached its usage limit (until 2 Dec 2026 14:41), so a Claude reviewer stood in (about
211,000 tokens): no high-severity findings, and nothing that makes an alarm later. Fixed:
1. Siri's amount question could lose the start (silence, Cancel, a Shortcut or an older widget
   button that can't ask): the feed now starts with no amount, on the phone and the watch.
2. The wheel never went away, so a Start tapped 40 minutes later logged the feed 40 minutes late:
   it now waits 10 minutes (`StartAmountQuestion`), and the watch's screen goes when a feed starts or
   finishes elsewhere.
3. Builds 15 to 17 drop a running feed's made-up amount on a save: noted above (FP9).
4. A Shortcut's amount taken larger than the known made-up amount is asked again: kept (Siri asks).
5. "Add a bottle" by Siri could say "120 ml made up" for a feed finished during the question: it
   now treats it as a finished feed (both amounts, the one said given back for a yes).
6. Siri asked the amount while a feed already ran: it no longer asks.
7. The form's running bottle with no made-up amount keeps its amount-taken wheel, as before.
Tests added: the wheel's 10 minutes, an older watch's taps read with no amount.

## Tests

- Core (`MadeUpAtStartTests`): a start with an amount (version 5), kept while the feed runs, through
  edits and Undo of Finish; the watch's start and Bottle with an amount, an amount out of range, a
  start or bottle with no amount, the capability; the panel's question starts at "Any left"
  (`DetailChoices`); counts unchanged by a running bottle's made-up amount.
- App and tap tests (`MadeUpAtStartFlowTests`): Start feed, Formula, the wheel, Start; Cancel;
  Finish, All gone; a bottle added during a breastfeed. The audit's `testMadeUpAtStart`.
- Feeding Dev: `-homeStartAmount formula` opens the start wheel; the watch's `-watchScreen
  startAmount`.
