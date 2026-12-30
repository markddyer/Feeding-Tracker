# Logging the other parent's feed (23 Dec 2026)

Parent A asked (23 Dec 2026): logging for the other parent should be the same as logging for
yourself, at the start and at the end. Finishing Parent B's feed gave no way to say the bottle was
all gone, or how much was left. Since 14 Nov 2026 only the parent who started a feed had its
buttons, "because only they know what the feed is"; the other phone had one soft "Finish for Sam",
and the feeder's phone then offered to add the details.

## Decisions (Parent A, 23 Dec 2026)

| # | Question | Answer |
|---|---|---|
| OF1 | How far the match goes | **B) The same buttons while it runs, and "For Sam" at Start feed.** Left, Right, Bottle (with its made-up amount), Pumping, Stop · discard and Finish on either phone and either watch; Finish asks the details on the one it was tapped on. Start feed can start a feed as the other parent's, so it shows and counts as theirs on both phones. |
| OF2 | Both phones change the same feed | **B) The later change wins**, as for any other entry. A feed's sides and bottles are saved together, so a side added on one phone while the other adds a bottle, before the two have synced, can be lost. The feed's start is saved apart, so the alerts can't be. |

## How it works

- **Whose feed** is `Event.feeder` (`Store/OthersFeed.swift`): its "done by" when it has one, else
  the parent who started it. The screens name the feed by it: Home's top tile, the last feed's
  picture, "Finish for Sam", the watch's page and face, the Lock Screen's words and Siri's. "Who did
  what" still counts by `WhoDidIt`, where a "done by" wins too.
- **The phone**: `duringFeed` in `App/Home/FeedControls.swift` draws every running feed.
  "Finish for Sam" is coral now, as Finish is. Stop asks "Remove Sam's feed?". The top tile says
  "started 03:10 by Sam", or "for Sam" when this parent started it for them.
- **After Finish**, the phone it was tapped on opens the details panel (the made-up amount if it
  isn't known, "Any left in the bottle?", the sides), also after a Finish from the Lock Screen,
  Siri or the watch. The feeder's phone still offers the same panel while the feed has no side and
  no amount taken; once either phone answers, both close.
- **Start feed** has "For Sam" between Now and Just finished: Left breast, Right breast, Expressed
  milk, Formula, saved with Sam as "done by" (`startFeed(… doneBy:)`). A bottle-only phone shows the
  sides here too, as "How you feed" is about its own parent; they go once "Who breastfeeds?" names
  someone else or nobody. The made-up wheel says "Sam's feed" over its question. A bottle-only
  phone's "Breastfeed (Sam)" stays where it was.
- **The watch**: the other parent's feed has the running feed's page, "SAM'S FEED" beside the clock
  and a dot in their colour, and its Finish opens "Add to this feed". Its phone must list the
  capability `othersFeed`; with an older phone the page stays as it was, "Finish for Sam" alone. A
  double tap never finishes the other parent's feed, and a tap on the watch face during it still
  only opens the app.
- **A late tap is safe**: Stop · discard removes a feed only while it runs, on the phone
  (`discardRunningFeed`) and from the watch, whoever started it. A feed finished meanwhile stays,
  and the phone's question closes.
- **The first answer closes both panels**: once the other parent has given a side or a bottle, with
  every bottle's amount, the panel on this phone and this watch goes (`detailsAnswered(byOtherThan:)`,
  the watch's `answeredElsewhere`), though more could still be added in the form.
- **Siri**: "Add a bottle" goes on the running feed whoever started it, and "Finish the feed" already
  asked its details for either parent's.
- **Not changed**: Siri, the watch and the Lock Screen start this parent's own feeds only. Just
  finished and Earlier are fixed in the editor's "Done by". A wake-up that Start feed ends is still
  saved as this parent having got up.
- **The data**: nothing new is stored and the schema is unchanged (`doneBy` has been in it since 21
  Nov 2026). The alerts read a feed's start, never whose it is. No AI part changed.

## Asked again (30 Dec 2026)

Parent A asked to say who is giving the feed while starting it: a parent with their hands full asks
the other to start it on their phone. That is OF1's "For Sam", built on 23 Dec 2026 but not sent to
the phones. It was finished then: three tap tests looked for the wrong words, and Codex
(`gpt-6.2-sol`, high effort, 148 s, 1.85M tokens in, 1.71M of them cached, 8,900 out) found four
points, all fixed: a late Stop from the parent who started a feed for the other one could remove it
once finished; Undo of Finish on the watch, and "Breastfeed (Sam)" before the phone's answer, showed
the feed as this parent's; the panels didn't close together; and Siri on a watch with an older
iPhone build added a bottle that phone turns down. Its second round (134 s, 1.20M in, 1.10M cached,
8,000 out) found three more, also fixed: Finish, Undo and Stop on a watch out of reach, where Stop
can arrive before the Undo (Stop now removes a feed this parent finished before the tap); the
offer's panel went after its first side, before the bottle's amount (it stays now, until Done or a
complete answer); and an open panel compared two phones' clocks (it goes by the change itself now;
the watch, and a panel opened after the answer, still compare them).

## Checks

- Core: `OthersFeedTests` (whose feed; the watch's side, bottle and discard; the offer going to the
  feeder and ending once answered; a late Stop; Undo of Finish; the panels closing together; Stop after an Undo of Finish), and the older tests that held the old rule (`WatchStateTests`,
  `WatchActionsTests`, `MadeUpAtStartTests`, `VoiceLogTests`).
- App: `HomeFactsTests` (a feed started for this parent is theirs).
- Tap tests: `OthersFeedFlowTests` (a bottle on Sam's feed, "Finish for Sam" and what was left; Stop's
  question; "For Sam" on both kinds of phone; the offer staying open after its first side), and
  `BottleOnlyBreastfeedFlowTests`, whose feed now ends with "Finish for Sam".
- Seen in the simulators: the phone's list, wheel and running feed, and the watch's page at 49 mm and
  42 mm, day and night, against the screens' real corners (30 Dec 2026).
