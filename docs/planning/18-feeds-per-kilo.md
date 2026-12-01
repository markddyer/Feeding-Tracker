# Feeds per kilo, finished bottles and the growth chart

**Asked by Parent A on 29 Nov 2026.** Add to "Bottles through the day" (`14-bottles-through-the-day.md`) the NHS guide of about 150 to 200 ml of milk per kilo of the baby's weight a day, from the last weight, so the parents can see whether the baby is under or over it. Parent A then asked for research first: the health visitor told them that a bottle-fed baby can keep drinking by reflex when no longer hungry, and gain more weight than it should. It must also work for families who feed formula only, and for babies fed expressed breast milk by bottle.

**Status: decided 29 Nov 2026 (FP1 to FP4); the look is next (mockups), then the build.** The parents read the research below (also as a page for their phones) and chose ideas A, B and C of "Ideas to talk about", not D.

## What the app does (decided 29 Nov 2026)

| # | Question | Choice |
|---|---|---|
| FP1 | Which ideas | **A, B and C.** A: each whole day's bottles in ml per kilo of the last weight, beside the guide words for that milk. B: log how much went into a bottle as well as how much was taken, and show how many bottles were finished. C: the weight graph with the growth chart's centile lines. **Not D** (a band on the graph, or "under" and "over" words). |
| FP2 | A day with a breastfeed | **A) Show the number, with a note**: "Breastfeeds aren't measured, so they aren't in this number." Not B (hide it). |
| FP3 | The words for breast milk | **A) HSE's words, named**: "Babies age 1 to 6 months who are only fed breast milk take about 750ml a day." marked "HSE, Ireland's health service", with its link, ticked by a parent before it shows, as the NHS passages are. The formula words are NHS 111 Wales's. Not B (NHS words only, with no amount for breast milk). |
| FP4 | The growth chart now | **A) Build it for the household now** (TestFlight): the lines from the WHO's weight-for-age data, from 2 weeks old, with no words about the lines. **Before any other family uses the app:** settle the WHO data's terms of reuse and whether the chart makes Little Log a medical device (the RCPCH's own digital growth charts are registered with the MHRA as a Class I device). Not B (research first) or C (leave it out). |

### The look (decided 29 Nov 2026, from mockups)

Mockups (day and 3am): `designs/feeds-per-kilo-20261129/round1.html` in the gstack design folder.

| # | Question | Choice |
|---|---|---|
| FP5 | B: how a bottle's amounts are logged | **B) Made up, then "Any left in the bottle?"**: the amount wheel asks "How much made up?"; then "All gone" (the main button, with the amount) or "Some left", which opens a second wheel, "How much left?", and Save ("took 90 ml"). The app works out what was taken (made up minus left). Not A (two wheels side by side) or C (taken first, then "Was the bottle finished?"). |
| FP6 | A: the look on "Bottles through the day" | **B) Yesterday big, the week small**: "Yesterday, per kilo", the number large, the milk, the last weight with its date and the finished bottles under it; then a small table of the 6 days before (Day, ml, Per kg, Finished), the notes under the table, then the guide words. Not A (a line for each day). |
| FP7 | C: where the lines show | **A) On the weight tile and the weight page** (against the recommendation, B: the page only). The tile's lines were unnamed at first; on 30 Nov 2026 Parent A found them "just a bunch of lines", so the tile names them too, at 200 pt tall, and asked for fewer: both charts now draw 5 of the 9 lines, every other one (0.4th, 9th, 50th, 91st, 99.6th), evenly spaced, each gap two centile spaces (`CentileLine.shown`). |
| FP8 | The watch and Siri | **B) Now, all together** (against the recommendation, A: the phone first): the watch and Siri also ask the made-up amount, then "any left?", as the phone does (FP5). |
| FP11 | Where the latest weight sits (asked 30 Nov 2026) | **A) The red book's way**: beside the latest weight on both charts, "On the 9th" when within a quarter of a centile space of a line, otherwise "25th–50th" (spoken "between the 25th and 50th"), or "Below the 0.4th" / "Above the 99.6th", from all nine lines though five are drawn (`WeightForAge.position`, `CentilePosition`). Not B (an exact centile such as "37th": more precise than home scales) or C (no number). Parent A knew this says where the baby sits, which FP4's lines alone didn't, and that the RCPCH's own centile software is a registered medical device: for the household now, checked before any other family uses the app. No colours, no "low", "high" or "normal"; the AI never sees it. |
| FP9 | An older build on the other phone (Codex review, 2) | **B) No wait** (against the recommendation, A: ask the new questions only once both phones and each watch run the new build). The parents update from TestFlight on the same day. Until a phone updates, a feed with a made-up amount shows there without its details (it can't be changed or deleted on that phone), and its graphs leave out that feed's ml. Alarms are unchanged. |
| FP10 | The public code (Codex review, 11 and 12) | **A) Keep them private**: the WHO data and the two guide passages (NHS 111 Wales, HSE) stay in a gitignored file on the Mac, like `Config/Local.xcconfig`, and are built into the household's builds only. Before any other family: ask NHS 111 Wales and HSE for permission and settle the WHO data's licence (GPL-3.0, with the App Store). Not B (publish them with WHO's licence) or C (links, not quotes). Checked 29 Nov 2026: NHS 111 Wales's terms forbid copying without permission; HSE names no terms; the WHO data is GPL-3.0; nhs.uk's words are under the Open Government Licence. |

### What changes in the rules

Parent A changed two rules for this (29 Nov 2026), within the household's TestFlight app:

- **The hard rule on verdicts** (`CLAUDE.md`) said "never set the baby's numbers against targets, thresholds or other babies". It now allows two things, both with no verdict: the guide words beside the per-kilo number (FP1 A, FP3), and the centile lines on the weight graph (FP1 C, FP4). Still never: "under", "over", "too much", "too little", "normal", "crossing a line", red or green, or a colour by band. Doc 14's "no limit line, no normal band" stands for the bottles chart itself.
- **The intended purpose** (`12-ai-insights-gauntlet.md`) says Little Log "does not assess the baby's health". The app still never says what a number means. Before any other family uses the app, check the purpose again against these two screens (FP4).
- **The AI sees none of it:** not the per-kilo number, not made-up amounts, not the centiles. The facts sheet (`InsightFacts`) is unchanged, and the new guide passages are never offered to the AI's chooser.

## The plan (engineering detail)

### A: the number beside the right guide

- **Where:** the "Bottles through the day" page (`App/Graphs/BottlesThroughDay.swift`), under its chart, as a part of its own for whole days: yesterday and the 6 days before. Today is never shown (part of a day is always short of a daily amount).
- **Each day:** the formula ml and the expressed ml (as logged, from `FeedDetails.ml(of:)`), their total, the last weight on or before that day with its date, and the total in whole ml per kg. A day with no bottles shows nothing. No weight logged yet: "Log a weight to see ml per kg." A weight more than 14 days old is shown with its date, as always; nothing else changes.
- **A day with a breastfeed** (FP2): the number with "Breastfeeds aren't measured, so they aren't in this number."
- **The words:** for a day with formula, the NHS 111 Wales passage; with expressed milk, the HSE passage; with both, both, each beside its own milk's ml. Each passage only within its own ages: formula from day 7 to 6 months; breast milk from 1 to 6 months (from the baby's birth date). Outside them, the number shows alone. A passage shows only once ticked (FP3), within 90 days, as the NHS passages are.
- **Counting:** `perKiloDays` in `FeedingCore/Sources/FeedingCore/Insights/` (pure, Linux-tested), from the same snapshots and day rules as `bottlesThroughDay` (copies logged on both phones hidden; the household's clock; clock changes). Growth entries' grams as stored.
- **The passages:** two new entries beside the NHS passages, with a publisher name (today every passage says "Information from the NHS website, as at"); HSE's says "Information from HSE, Ireland's health service, as at". Kept out of the AI's chooser (a flag the chooser reads).

### B: made up and left over

- **Stored:** `Bottle.madeUpML: Int?`, in the encrypted payload (no CloudKit schema change). A feed with a made-up amount needs a new `EventPayload` version (an older build leaves it unread rather than dropping the field when it saves). Both parents update from TestFlight first.
- **Finished:** a bottle with both amounts and taken equal to or more than made up. A bottle with no made-up amount counts as neither.
- **Shown:** History's rows and the feed editor ("90 of 120 ml"); the "Bottles through the day" page per whole day: "Finished 6 of 8 bottles" (and "2 with no made-up amount"); the whole-log spreadsheet gets a "Made up ml" column (doc 17 LE2, everything). The health visitor summary is unchanged for now.
- **Logged (FP5):** (since 1 Dec 2026 the made-up amount is asked before a bottle starts, where a screen can ask it, and Finish asks only "Any left?": `21-made-up-at-start.md`) after Finish, and in the feed editor: "How much made up?" (today's wheel, renamed), then "Any left in the bottle?": "All gone" saves taken = made up; "Some left" opens "How much left?" and Save stores taken = made up minus left (never below 0). Done with no amount stays as today. An older entry with only a taken amount is edited as today's single wheel.
- **The watch and Siri (FP8), in the same build:** the watch's amount screen asks the made-up amount, then "All gone" or "Some left" with its own amount screen (`Watch/App`, `WatchRequest` carrying the made-up and left amounts; `applyWatch` in `FeedingCore`). Siri's "Add a bottle" and "Finish the feed" (doc 15's `VoiceLog`, `SiriAmount`) ask "How much did you make up?", then "Was it all gone?"; a "no" asks "How much was left?". Each answer read back for a "yes", as now. Watch and Siri screens checked on the 42 mm, 46 mm and 49 mm simulators and on the Duo and the Ultra 4.

### C: the growth chart's lines

- **The data:** the WHO Child Growth Standards' weight-for-age L, M and S values by day, for girls and boys, birth to 2 years, kept in the app (about 1,460 rows). Each centile line is M·(1 + L·S·z)^(1/L) for the z of the UK-WHO chart's 9 lines (0.4th, 2nd, 9th, 25th, 50th, 75th, 91st, 98th, 99.6th). Lines from 2 weeks old, as on the UK-WHO chart (its first 2 weeks use UK data from the RCPCH, not used here).
- **Girls or boys:** the app doesn't know. A new encrypted household setting, asked once when the chart first shows ("Which growth chart? Girls / Boys"), changeable in Settings.
- **Where (FP7):** the weight tile on the Graphs tab (lines small and unnamed, "Lines: the growth chart for girls, from 2 weeks.") and the weight page (`RhythmTiles.swift`, `GraphCharts.swift`): the 9 lines thin and muted behind the weights, each named at its right end on the page ("50th"), no shading, no colours by band, no words about where the weights sit. The age in weeks along the bottom.
- **Not covered:** a baby born before 37 weeks needs corrected age on the chart; the chart says so in its About line, and corrected age is a later step.
- **Counting:** `GrowthCentiles` in `FeedingCore` (pure, Linux-tested against the WHO's published centile tables).

### Order of work

1. Mockups of A, B and C (day and 3am), and the parents' pick (done, FP5 to FP8).
2. Codex reviews this plan (B changes stored data).
3. C's data and lines; A's counting and passages; B's field, editors, History, the page and the spreadsheet. Tests for each: core tests on Linux, app tests, tap tests for the page, the editor and the chart, and the audit.
4. Codex reviews the build; the full suite; Test Log on the Duo; then a TestFlight build with the model tests (the AI parts' folders change).

### Codex's review of the plan (29 Nov 2026)

`gpt-6.2-sol`, high effort, about 183,000 tokens: 15 findings (2 critical) and test gaps. All are taken into the plan as below; findings 2 and 11/12 were put to the parents (FP9, FP10). Where this list and the sections above differ, this list wins.

1. **(Critical) A version-5 feed written as version 1.** `EventPayload.currentVersion` becomes 5; `neededVersion` is 5 whenever any bottle has a made-up amount, enforced where the payload is encoded, for adds, edits and merges alike. A feed with no made-up amount stays version 1. Tests: adding a made-up amount to a v1 feed writes v5; merging v1 and v5 gives v5.
2. **An older phone can't read a v5 feed** (FP9 B: no wait). (Replaced on 1 Dec 2026 by `21-made-up-at-start.md`: a running feed may hold a made-up amount, as every build in use reads version 5.) A running feed never gets a made-up amount: amounts are asked after Finish, and a bottle added to a running feed (watch, Siri, Add to this feed) gets its amounts in the panel after Finish. So an older phone can always finish a running feed. A phone moved back to an older build shows v5 feeds without details, as for any newer payload.
3. **The bottles merge as one field.** `ml` and `madeUpML` travel together under the `.bottles` stamp; the whole-array merge stays as it is; notes and other fields still merge apart. The feed editor reloads the feed before saving if its `.bottles` stamp changed since it opened.
4. **Zero is a real amount.** One rule in `FeedingCore` for the phone, the watch and Siri: 0 ≤ left ≤ made up; taken = made up − left, and 0 is kept (not turned into "no amount"); "Done" with no amount stays nil. Finished = both amounts known and nothing left; "Finished 6 of 8" counts only bottles with both. The made-up wheel starts from the last made-up amount (a new helper; today's starts from the last taken). The watch's minimum of 5 ml doesn't apply to "left".
5. **What the totals mean.** Graphs, the health visitor summary and the AI facts keep counting the amount taken (`ml`), as now. The spreadsheet gets "Made up ml" as an 18th column at the end (the sum of a feed's known made-up amounts; 0 as 0, unknown blank), and Details lists each bottle as "expressed 90 of 120 ml". Under FP9 an older build undercounts a v5 feed's ml until it updates.
6. **(Critical) The watch and the phone on different builds.** A new `WatchAction` for the pair of amounts; the phone keeps accepting today's taken-only actions. The phone's `WatchState` lists what it can take (`capabilities`), and a watch whose phone doesn't list the new action keeps today's taken-only screens, so no tap is lost. (This is not FP9's wait: the new questions still start at once.)
7. **A late watch tap over a newer answer.** The new action names the feed, the bottle and the amounts it replaces; the phone applies both amounts together, and drops a today's-style taken-only tap on a bottle that has since got a made-up amount. Replays change nothing (the watch picks the IDs, as now).
8. **Siri asks twice in one go.** New parameters for made up, all gone and left; the existing `ml` keeps meaning "taken" for saved Shortcuts. Finish saves the feed first, then asks. Cancelled at "Any left?": the bottle keeps its made-up amount with no taken amount, and the panel asks later. The target bottle and an empty amount are checked again inside the save; Siri says what was saved. The Lock Screen widget's Finish still asks nothing.
9. **The 7 days.** Always the 7 household dates ending yesterday, whatever day the chart above shows. Feeds by their start, as in `bottlesThroughDay` (`visibleSnapshots`, clock changes); a feed still running from yesterday counts on its start day with its known amounts. The weight: the latest weight above 0 logged before that day's next midnight, ties broken by entry ID. A day whose bottles have no amounts says "No amounts logged"; a day with some missing says "2 bottles with no amount".
10. **Mixed days and ages.** Each milk's ml beside its own guide; the breastfeed note beside the number. Ages from the logged day: day 7 is the birth date plus 7 days; months are calendar months (the same date next month, the last day for a shorter month). No birth date: no guide words.
11. **Keep the guides from the AI.** The two guides are their own small list (`FeedGuides`), not in `NHSPassages`, so no card, Ask answer, NHS link or answer check can reach them. Ticks use the same synced records (`passageCheck-<id>`), within 90 days of the household's today, with each publisher's own name and link. Their text comes from the private file (FP10). Tests: a card's and an Ask request's text never hold a guide's ID, a made-up amount, a per-kilo number, the chart choice or a centile.
12. **The WHO data, exactly.** `weianthro.txt` from the WHO's `anthro` repository at a pinned commit (sex 1 boys, 2 girls; kg; by day), birth to 2 years, in the private file (FP10). The 9 lines use the UK chart's own z-scores: −2.67, −2, −1.33, −0.67, 0, 0.67, 1.33, 2, 2.67 (the RCPCH's nine-centile format), not values worked back from the names. For L = 0, M·exp(S·z). Linux tests use made-up L, M and S values; a Mac-only test checks the private file against the WHO's published tables when the file is there.
13. **Girls or boys, synced.** Its own encrypted `Setting` record with a fixed key (`growthChart`): girls, boys or no lines; unset means not chosen yet; two phones choosing apart follow the usual later-change rule.
14. **One chart model for tile and page.** Age in days along the bottom (today the charts use dates), the weight scale fitted to the lines in view and the weights, a chart even with one weight. The plain weight chart stays for no birth date, no choice, "No lines", or an age past the data. "No lines" is also the choice for a baby born before 37 weeks, until corrected age is built.
15. **The rules first.** `CLAUDE.md`'s hard rule and the intended purpose get FP1's two exceptions and FP3's HSE source before any code (done 29 Nov 2026); VoiceOver and Siri words carry the same "no verdict" rule.

**Test gaps added:** two phones on v1 and v5 (both merge directions, an older phone's pending edit, going back a build, alarms the same on the older build); spreadsheet, graphs and the health visitor PDF with known, skipped and zero amounts; the watch and phone on different builds both ways, offline replay, taps twice or out of order, a phone correction at the same time; Siri cancelled after each question on a locked phone, saved Shortcuts with `ml`, the widget's Finish; whole days across midnight, both clock changes, a 30-minute time zone, travel, the clock set back, hidden copies and "They were two"; weights the same day and in the future, day 7 and month ends, breastfeed and mixed days, a tick running out; the growth lines for both sexes, days 13 and 14, the last day of data, a 29 Feb birth date, one weight, no birth date, the choice synced and changed on both phones, the tile and page alike by day and at 3am, with VoiceOver.

## Built (30 Nov 2026)

- **B, the stored data:** `Bottle.madeUpML`, `EventPayload` version 5 (checked where the details are written), `BottleAmounts` and `FeedDetails.setAmounts` (the one rule), `FeedDetails.bottlesAfterEdit` (the editor's save, bottle by bottle), `lastMadeUpAmount`. The spreadsheet's 18th column. Tests: `MadeUpBottleTests` (18).
- **B, the screens:** the phone's panel (`AmountQuestion`) and form (`EventEditor`), History's "90 of 120 ml"; the watch (`WatchMadeUpFlow`, `WatchAnyLeftScreen`, the `amounts` tap behind `bottleAmounts`; a running feed's `amounts` waits for its Finish); Siri on the phone and the watch (`SiriAmounts`). **One change from Codex's point 8:** a conversation stopped at "Was it all gone?" saves no amounts (the two are always saved together, as on the phone and the watch), and the app's panel asks both.
- **A:** `perKiloDays` (tests: `PerKiloTests`, 17), `PerKiloTile`, `FeedGuides` from `Private/feed-guides.json`, their ticks in Settings › NHS information › Other sources. `FeedsPerKiloPrivacyTests` (2) check that a card's and an Ask request's text hold none of it.
- **C:** `GrowthCentiles` (tests: `GrowthCentilesTests`, 10), `GrowthData` from `Private/weianthro.txt` (WHO `anthro` commit `b776d8a`), `GrowthLinesChart` on the tile and the page, "Which growth chart?" and Settings › Growth chart.
- **The outside review of the build** (30 Nov 2026): Codex had reached its usage limit until 2 Dec 2026 14:41, so a Claude reviewer stood in, as the global rule says (about 304,000 tokens): 12 findings. Fixed: (1, critical) a build without `Private/` failed, as the resources were listed; XcodeGen's `preGenCommand` now makes empty stand-ins, and a fresh copy with no `Private/` builds; (2) two weights on one day are now taken by time, not ID; (3) a breastfeed logged with no sides gets the note (the app's `isBreastfeed` rule), and a feed from a newer version is said; (4) a running feed never holds a made-up amount: a feed saved as running or reopened drops them and goes back to version 1 (`keepRunningFeedReadable`), and the form offers them only on a finished feed (replaced by `21-made-up-at-start.md`, 1 Dec 2026); (6) the watch's "How much made up?" starts from the last made-up amount (`WatchState.lastFormulaMadeUpML`, `startMadeUp`); (7) the form's Left wheel shows an amount between steps, and Siri's made-up range is 5 to 300 ml; (8) Shortcuts' Made up and Left are read back and used; (9) Settings counts the guides waiting for a tick; (10) VoiceOver's words for an empty day and the watch's Back and Next; (11) the table leaves out days with no bottles, and "with no made-up amount" counts right; (12) a comment put back together. **(5) put to Parent A:** an older build that changes a feed's start (or deletes it) at the same moment as the other phone saves its made-up amounts loses its change, so its alarms could use the old start. Parent A chose **A) accept it** (FP9 stands, against the recommendation B, to wait for both phones), knowing the safety rule: the parents update from TestFlight on the same day, and the risk is only a clash on the same feed during that day.
- **App tests:** `FeedsPerKiloTests` (8, two of them only where `Private/` is: the guides' words, and the WHO data against the WHO's published weights). **Tap tests:** `FeedsPerKiloFlowTests` (4), and `AmountWheelFlowTests` changed for Next and All gone.

## What the sources say

### 1. The 150 to 200 ml per kilo guide is for formula

- **NHS 111 Wales**, "Infant formula: common questions", under "How much formula does my baby need?" (last updated 19 Apr 2021): "Newborn babies need quite small amounts of formula to start with. By the end of their first week, most will need around 150 to 200ml per kilo of their weight a day until they're 6 months old. This amount will vary from baby to baby."
- **Nottinghamshire Healthcare NHS Foundation Trust**, "Formula feeding" (no date): "After your baby's first week, as a rough guide, they'll be taking 150-200ml per kg of their weight per day until they're around the age of 6 months."
- **The main NHS website** (nhs.uk, "Formula milk: common questions", reviewed 8 Sep 2023, review due 8 Sep 2026 and now late) gives no amount per kilo: "Newborn babies need quite small amounts of formula to start with. The amount will vary from baby to baby." Its "Bottle feeding advice" page (reviewed 2 Apr 2024): "All babies are different. Your baby will know how much milk they need."
- **How to tell if a baby gets enough**, NHS 111 Wales and nhs.uk, both: "Your baby's weight gain and the number of wet and dirty nappies will tell you whether your baby is getting enough formula." NHS 111 Wales adds: "If you have any questions or concerns about your baby's weight gain, speak to a midwife or health visitor."

So the figure is a formula guide, from the end of the first week to 6 months, and every source calls it rough.

### 2. Breast milk, expressed or not, does not follow the per-kilo guide

- **HSE (Ireland's health service)**, "How much breast milk to express" (reviewed 18 Feb 2026): "Babies age 1 to 6 months who are only fed breast milk take about 750ml a day." "700ml to 900ml a day" after 4 to 5 weeks, "about 90ml to 120ml per feed". "Your baby's milk intake usually stays about the same between months 1 and 6. But it may increase during growth spurts."
- **KellyMom** (an IBCLC's site, updated 22 Aug 2026): "exclusively breastfed babies take in an average of 25 oz (750 mL) per day between the ages of 1 month and 6 months", "a typical range of milk intakes is 19-30 oz per day (570-900 mL per day)", and "Current breastfeeding research does not indicate that breastmilk intake changes with baby's age or weight between one and six months." It also says weight- and age-based estimates "overestimate the amount of milk that baby actually needs".

What this means in numbers: about 750 ml a day stays the same while the baby grows, so the same milk is fewer ml per kilo each month. The formula guide's band rises with the weight.

| Weight | 750 ml a day is | Formula guide, 150 to 200 ml per kg |
|---|---|---|
| 3.5 kg | 214 ml per kg | 525 to 700 ml |
| 4 kg | 188 ml per kg | 600 to 800 ml |
| 5 kg | 150 ml per kg | 750 to 1,000 ml |
| 6 kg | 125 ml per kg | 900 to 1,200 ml |
| 7 kg | 107 ml per kg | 1,050 to 1,400 ml |

**The risk:** for a baby fed breast milk, the formula band would look "under" from about 5 kg, at a normal breast-milk amount, and could push parents to give more. That is the opposite of what the parents want. The breast-milk figures come from babies fed at the breast; a baby fed by bottle may take more (section 4).

### 3. Babies fed formula take more than babies fed breast milk

- **The DARLING study** (Heinig and others, American Journal of Clinical Nutrition, 1993, PMID 8338041): energy intake at 3, 6, 9 and 12 months "(85.9, 80.1, 83.6, and 89.8 kcal.kg-1.d-1) among BF infants vs (98.7, 94.7, 93.6, and 98.0 kcal.kg-1.d-1) among FF infants". "Gains in weight and lean body mass were lower in BF than in FF infants from 3 to 9 mo." "there is no evidence of any functional advantage to the more rapid growth of FF infants."

### 4. The bottle itself can lead to overfeeding, whatever milk is in it

This is the health visitor's point.

- **Li, Fein and Grummer-Strawn** (Pediatrics, 2010, PMID 20457676, 1,250 babies in the US Infant Feeding Practices Study II): "only 27% of infants fed exclusively at the breast in early infancy emptied the bottle or cup in late infancy, 54% of infants who were fed both at the breast and by bottle did so, and 68% of those who were fed only by bottle did so." "When feeding formula and expressed milk were considered separately, similar dose-response relationships were observed." Conclusion: "Bottle-feeding, regardless of the type of milk, is distinct from feeding at the breast in its effect on infants' self-regulation of milk intake." (An observational study, from the mothers' reports.)
- **NHS Best Start in Life**, "Feeding on demand" (no date): "Feeding your baby when they are hungry, rather than following a schedule, can reduce the risk of overfeeding." "Watch your baby for signs that they are finished or need a break, as this gives them time to feel full and avoid overfeeding." "Keep the bottle almost horizontal – just very slightly tipped to prevent the milk flowing too fast." "Never force your baby to finish the bottle – always be led by your baby."
- **UNICEF UK Baby Friendly Initiative and First Steps Nutrition Trust**, "Responsive bottle feeding" (updated Nov 2024): "Watch your baby and follow the cues for when they need a break. Signs will differ from one baby to the next. For example, they may splay their fingers and toes, spill milk out of their mouth, stop sucking, turn their head or push the bottle away. Gently remove the teat or bring the bottle downwards to cut off the flow of milk." "Your baby will know how much milk they need at each feed. Forcing your baby to finish a feed can be a stressful experience and can mean your baby takes more than they need."
- **Kent Community Health NHS Foundation Trust**, "Feeding your baby responsively": "If bottle-fed babies take more than they need, their stomachs can be overstretched." "Feeding a bottle-fed baby every time they cry can lead to overfeeding." Signs of a full baby: "push out the teat or don't pull it back into their mouth", "start dribbling milk", "turn their head or push the bottle away", "fall asleep". "Don't force your baby to finish a bottle however tempting it is to have that last bit of milk gone."
- **East of England Community Health and Care NHS Trust** (Cambridgeshire and Peterborough), "Responsive bottle feeding": "Responsive bottle feeding includes both expressed breastmilk and formula feeding." "Your baby does not need to finish the bottle at every feed."
- **The reflex** (City of Toronto, "Feeding baby with a bottle", 2019): after a feed a baby "may still have small sucking movements, this is a reflex and does not mean your baby is hungry." KellyMom lists among the causes of overfeeding "Fast flow bottles. Always use the lowest flow bottle nipple that baby will tolerate." and "Using bottle feeding as the primary way to comfort baby."

## What this means for the app

- **One band can't fit both milks.** Formula has a per-kilo guide. Breast milk has a flat daily amount that does not rise with weight. A mix of the two has neither.
- **A daily total says little about the reflex.** The sources measure overfeeding by the bottle: whether the baby empties it, and the signs of fullness during a feed. Little Log logs how much was taken, not how much was made up, so it can't show "emptied the bottle" today.
- **Only whole days.** Part of a day is always under a daily amount.
- **Health visitors judge by weight gain and nappies,** on the growth chart in the red book (UK-WHO), not by ml per kilo.
- **The law.** An app that says whether this baby is under- or overfed is likely a medical device in the UK (MHRA), with registration and checks before it goes to other families. The app's written purpose (`12-ai-insights-gauntlet.md`, "Intended purpose") says it "does not assess the baby's health". Within the household, on TestFlight, this is Parent A's call; it matters before any other family uses the app.

## Ideas to talk about (none decided)

1. **The number beside the right guide for the milk.** For each whole day: the bottles in ml per kilo of the last weight (with its date), and below it the words for that milk: the NHS 111 Wales formula sentence for formula; HSE's "about 750ml a day" for breast milk. No line and no verdict. Needs a choice for days with breastfeeds and for mixed days.
2. **"Made up" and "left over".** Log how much went in the bottle as well as how much was taken, and show how many bottles were finished each day. That is the sign the Li study measured, and the one the health visitor described. A new field in the feed's details (no CloudKit change: the details are in the encrypted payload).
3. **Weight on the growth chart.** The weight graph with the UK-WHO centile lines, as in the red book. What health visitors use. Not yet researched: where the centile data comes from and whether it may be used.
4. **A band, or "under" and "over" words, on the graph.** What was first asked. Needs a change to the hard rule and the intended purpose, a rule for each milk, and the legal point above.

## Sources

- NHS 111 Wales, Infant formula: common questions: https://111.wales.nhs.uk/livewell/pregnancy/bottleformulacommonquest/
- Nottinghamshire Healthcare NHS FT, Formula feeding: https://www.nottinghamshirehealthcare.nhs.uk/bis-formula-feeding/
- NHS, Formula milk: common questions: https://www.nhs.uk/baby/breastfeeding-and-bottle-feeding/bottle-feeding/formula-milk-questions/
- NHS, Bottle feeding advice: https://www.nhs.uk/baby/breastfeeding-and-bottle-feeding/bottle-feeding/advice/
- NHS Best Start in Life, Feeding on demand: https://www.nhs.uk/start-for-life/baby/feeding-your-baby/bottle-feeding/bottle-feeding-your-baby/feeding-on-demand/
- UNICEF UK Baby Friendly Initiative, Infant formula and responsive bottle feeding: https://www.unicef.org.uk/babyfriendly/baby-friendly-resources/bottle-feeding-resources/infant-formula-responsive-bottle-feeding-guide-for-parents/
- Kent Community Health NHS FT, Feeding your baby responsively: https://family.kentcht.nhs.uk/?p=34427
- Cambridgeshire and Peterborough, Responsive bottle feeding: https://cambspborochildrenshealth.nhs.uk/feeding-and-eating/responsive-feeding/responsive-bottle-feeding/
- HSE, How much breast milk to express: https://www2.hse.ie/babies-children/breastfeeding/expressing-pumping/how-much-breast-milk-express/
- KellyMom, How much expressed milk will my baby need?: https://kellymom.com/bf/pumpingmoms/pumping/milkcalc/
- Li R, Fein SB, Grummer-Strawn LM. Pediatrics 2010. doi:10.1542/peds.2009-2549 (PMID 20457676)
- Heinig MJ and others. Am J Clin Nutr 1993;58(2):152-161. doi:10.1093/ajcn/58.2.152 (PMID 8338041)
- City of Toronto, Feeding baby with a bottle: https://www.toronto.ca/community-people/children-parenting/pregnancy-and-parenting/breastfeeding/expressing-breast-milk/feeding-baby-with-a-bottle
