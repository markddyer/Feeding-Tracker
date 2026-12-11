# TODOS

Work put off on purpose, with why. Each item names where it was decided.

## Milestones journal (deferred in the CEO review, 17 Nov 2026)

- **A one-tap "Moment" button on the Lock Screen, Control Center and the watch** (X3, D10). One tap saves "a moment happened" with the time; the Journal later asks for the words and a photo. Put off to see first how often firsts are added from inside the app, and to keep the Lock Screen and watch uncrowded. Effort M. Reuses the Sleep and nappy widget and the Control Center controls. See `docs/planning/07-milestones-journal.md`.
- **Built 30 Nov 2026: a printable keepsake PDF** (X5, D12): the keepsake book, `docs/planning/19-keepsake-book.md`, in five themes.

(Added to the plan in the same review, so not deferred: a notification to the other phone for a new first (X1, D8), the "Firsts" list for the red book (X2, D9), Share (X4, D11), and up to 4 photos and short videos per first (X6, D13).)

## Who does what (deferred in the CEO review, 20 Nov 2026)

- **A weekly look back** (X4, D7). Each Sunday evening a quiet notice opens a short page on the week: feeds, nappies and nights, who did which part, and the longest sleep. Put off because the shared screen already shows a week and the "Last night" card covers each night; add it if the parents find they want a set weekly moment. Effort M. Reuses the shared screen's facts. See `docs/planning/09-who-does-what.md`. (22 Nov 2026: the AI insights' weekly "This week" card on Graphs, D15 of `docs/planning/12-ai-insights-gauntlet.md`, covers the week's feeds, nappies, nights and longest sleep, with no notice and no "who did which part" (D9). Look again after step 2 is built.)

## AI insights (engineering review of step 1, 22 Nov 2026)

- **Built 22 Nov 2026: a "pale or white" poo colour** (R9, D11): "Pale" on the phone's poo panel, the editor and the watch (`PooColour.pale`, `poo-pale` in `DESIGN.md`), and the AI's facts count it (`PooColours.pale`). Kept here for its context below.
  - **Why:** the NHS asks parents to show pale or chalky poo to a midwife or GP. D3's own example (the NHS's poo page beside a logged pale poo) can't happen without it.
  - **Pros:** a small change; `PooColour` is open, so older builds keep the value and save it back unchanged.
  - **Cons:** one more choice in a panel used at 3am; a new swatch colour in `DESIGN.md`.
  - **Context:** the colour list is `PooColour.known` (`FeedingCore/Sources/FeedingCore/Model/Details.swift`); the poo panel is in `App/Home/CareTiles.swift` and the watch's poo details screen. Start with the colour, its swatch and words, then the tests in `MoreThanFeedsTests`.
  - **Depends on:** nothing. Build it before step 2 (the daily card), so the card can show the NHS poo page beside it. Effort S (human ~3h / CC ~20 min). See `docs/planning/12-ai-insights-gauntlet.md`, R9.

## Wheels cut to a smaller frame (Parent A's D4 A, 2 Dec 2026)

- **Checked 3 Dec 2026: the bottle-amount wheels are safe, no change made** (`AmountWheel` in `App/Design/Components.swift`, `LeftWheel` in `App/Home/FeedControls.swift`, the "Left" picker in `App/Home/EventEditor.swift`, each `.frame(height: 130).clipped()`).
  - **Why it was asked:** on 2 Dec 2026 Change time's time wheel, cut the same way, took touches over its full height, and a tap on "10 min earlier" turned its hidden hours (build 20 shows that wheel whole).
  - **What the check found:** `WheelTapFlowTests` taps each button beside a bottle or pump wheel at the edge nearest the wheel (Start and Cancel under the made-up wheel, the "Made up" row and Save around "How much left?", the form's bottle row and "Add how much was made up", the pump's Save under two wheels side by side). Every tap pressed its button and every wheel kept its amount, twice over. The amount wheels are plain pickers, which take touches only where they show; the time wheel was a date picker, which doesn't. The tests stay, so a later change that breaks this is caught.

## Alarms (Codex's review of the sync fixes, 11 Dec 2026)

- **A start moved earlier with no signal, at night, by the parent who is not on duty.** Their phone gives the main alarm to the phone on duty, which hasn't heard of the change and still has the later time. The first alarm is then the backup, 30 minutes after the window closes, on the phone that made the change. Deleting the last feed the same way does the same.
  - **Why it is here:** the acknowledgement rule covers the rota and the settings, not feeds, and this was so before the sync fixes. It needs a decision, as the fix makes the phone of the parent who is asleep ring at night in this case.
  - **A way:** until iCloud has the change, the phone that made it alerts as if on duty (`reconcile`'s `pendingChanges`). Effort S to M. See `docs/planning/25-sync-fixes.md`.
