import FeedingCore
import SwiftUI

/// Something the last tap did that Undo can take back, for 10 seconds. Shown as `UndoCard`.
struct UndoAction {
    /// Which card this is, so closing it never closes a newer one shown by its own Undo.
    let id = UUID()
    let message: String
    let expiresAt: Date
    let perform: @MainActor () -> Void
    /// A quick log (a sleep, a nappy, a medicine) also offers Change time, for a tap made late.
    var changeTime: TimeChange?
    /// False for a card that only tells (Undo can't happen): it shows OK instead of Undo.
    var canUndo = true
    /// Who did it, with one tap to swap it to the other parent (X1, design D5).
    var swap: UndoSwap?

    /// `expiresAt` is for tests; the app's cards last the Undo window from now.
    init(message: String, changeTime: TimeChange? = nil, swap: UndoSwap? = nil, expiresAt: Date? = nil,
         perform: @escaping @MainActor () -> Void) {
        self.message = message
        self.expiresAt = expiresAt ?? Date().addingTimeInterval(HouseholdData.undoWindow)
        self.changeTime = changeTime
        self.swap = swap
        self.perform = perform
    }
}

/// The "who did it" picture on the Undo card (X1, design D5): Wee, Poo, Both, Fell asleep, Woke
/// up, Given and Bath. Lock Screen, Control Center and watch taps have no card; their entries are
/// fixed in the editor.
struct UndoSwap {
    /// The entry it changes: the one logged, or the first sleep a Woke up ended (the swap then
    /// changes every sleep of that wake-up, `HouseholdData.setGotUp`).
    let eventID: String
    /// Woke up swaps who got up, not who settled the baby (R3).
    var gotUp = false
    /// For Woke up: the wake-up the card is about. If the other phone reopens and ends the sleep
    /// while the card shows, the swap goes, rather than change a later wake-up (Codex review,
    /// 21 Nov 2026). Change time from the card keeps it.
    var wakeID: String?
}

/// The big buttons at the bottom of the home screen. Ordinary buttons in the content, pinned to
/// the bottom so they stay in reach, away from the Duo's fold in the laptop pose (plan v1).
struct FeedControls: View {
    let facts: HomeFacts
    let me: MemberID
    let babyID: String
    let onUndo: (UndoAction) -> Void

    /// The feed whose details are being filled in after it finished. Kept on the phone, so a feed
    /// finished from the Lock Screen or Siri (`QuickFeedRunner`) opens the panel here too.
    @AppStorage(Self.detailsKey) private var detailsForID = ""
    static let detailsKey = "home.detailsFor"
    private var detailsFor: String? {
        get { detailsForID.isEmpty ? nil : detailsForID }
        nonmutating set { detailsForID = newValue ?? "" }
    }
    @State private var choosingBottle = false
    /// The made-up amount asked before a bottle starts (`21-made-up-at-start.md`, MU1 B): a new
    /// feed's, or a bottle's added to the running feed.
    @State private var preparing: StartAmount?
    /// The running feed that Stop asks about removing.
    @State private var stopping: String?
    @State private var editor: EventEditor.Mode?
    /// The pump whose Finish is open, from the Pumping menu.
    @State private var finishingPump: PumpFinish?
    /// The feed whose "add the details?" offer was answered, so it doesn't come back.
    @AppStorage("home.detailsOfferAnswered") private var detailsOfferAnswered = ""
    @AppStorage(FeedingStyle.storageKey) private var feedingStyle = ""
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Counts feeds started or logged from Start feed's list, for the haptic.
    @State private var startTaps = 0

    private var store: HouseholdStore { AppModel.shared.store }
    private var bottleOnly: Bool { feedingStyle == FeedingStyle.bottleOnly.rawValue }

    /// On a bottle-only phone, the other parent named in "Who breastfeeds?": Start feed then
    /// offers "Breastfeed (Sam)" too (design DD15, 4B). Nil with no answer or "Nobody".
    private var breastfeedFor: (member: MemberID, name: String)? {
        guard bottleOnly, let other = store.data.breastfeeder?.member, other != me,
              let name = AppModel.shared.memberNames[other] else { return nil }
        return (other, name)
    }

    /// The panel after Finish asks for sides on a breastfeed, even on a bottle-only phone.
    private func panelBottleOnly(_ feed: EventSnapshot) -> Bool {
        bottleOnly && !store.data.isBreastfeed(feed)
    }

    var body: some View {
        VStack(spacing: 10) {
            if let feed = facts.feedInProgress {
                duringFeed(feed)
            } else if let preparing, preparing.feedID == nil,
                      StartAmountQuestion.isOpen(openedAt: preparing.openedAt, now: facts.now) {
                MadeUpStartPanel(milk: preparing.milk, start: startAmount(preparing.milk), confirmTitle: "Start",
                                 note: preparing.doneBy.map { "\(facts.name($0).capitalizedFirst)'s feed" }) {
                    self.preparing = nil
                } confirm: { ml in
                    // Left open past its 10 minutes (the screen redraws each minute): nothing starts.
                    if StartAmountQuestion.isOpen(openedAt: preparing.openedAt, now: Date()) {
                        startFeed(bottle: preparing.milk, madeUp: ml, doneBy: preparing.doneBy)
                    }
                    self.preparing = nil
                }
            } else if let id = detailsFor, let feed = store.data.events[id]?.snapshot, feed.event.deletedAt == nil,
                      let ended = feed.event.endedAt, facts.now.timeIntervalSince(ended) < 2 * 3600 {
                FeedDetailsPanel(feed: feed, me: me, bottleOnly: panelBottleOnly(feed)) { detailsFor = nil }
            } else if let offer = facts.feedFinishedForMe, offer.feed.id != detailsOfferAnswered {
                let who = facts.name(offer.by).capitalizedFirst
                FeedDetailsPanel(feed: offer.feed, me: me, bottleOnly: panelBottleOnly(offer.feed),
                                 note: bottleOnly ? "\(who) finished your feed. Add the bottle amount?"
                                                  : "\(who) finished your feed. Add the sides and bottles?",
                                 // The offer ends with the first detail; the panel stays for the rest.
                                 edited: {
                                     detailsFor = offer.feed.id
                                     detailsOfferAnswered = offer.feed.id
                                 }) {
                    detailsOfferAnswered = offer.feed.id
                }
            } else {
                idle
            }
        }
        .confirmationDialog("Which bottle?", isPresented: $choosingBottle) {
            Button("Expressed milk") { preparing = StartAmount(milk: .expressed, feedID: facts.feedInProgress?.id, openedAt: Date()) }
            Button("Formula") { preparing = StartAmount(milk: .formula, feedID: facts.feedInProgress?.id, openedAt: Date()) }
        }
        // A feed started or finished elsewhere meanwhile: the question goes.
        .onChange(of: facts.feedInProgress?.id) { _, running in
            if preparing?.feedID != running { preparing = nil }
            if stopping != running { stopping = nil }
        }
        #if FEEDING_DEV
        // `-homeStartAmount formula` (or `expressed`): the wheel before a bottle starts.
        .onAppear {
            if let milk = UserDefaults.standard.string(forKey: "homeStartAmount").flatMap(MilkKind.init(rawValue:)) {
                preparing = StartAmount(milk: milk, feedID: facts.feedInProgress?.id, openedAt: Date())
            }
        }
        #endif
        .confirmationDialog(stoppingTitle,
                            isPresented: Binding { stopping != nil } set: { if !$0 { stopping = nil } },
                            titleVisibility: .visible, presenting: stopping) { id in
            Button("Remove feed", role: .destructive) { stopFeed(id) }
        } message: { _ in
            Text("It will not be logged. To end a real feed, tap Finish.")
        }
        .sheet(item: $editor) { mode in
            EventEditor(mode: mode, me: me, babyID: babyID)
        }
        .sheet(item: $finishingPump) { finish in
            PumpFinishSheet(pumpID: finish.id, me: me, babyID: babyID, onUndo: onUndo)
        }
    }

    /// Stop's question names the other parent when the feed is theirs.
    private var stoppingTitle: String {
        guard let id = stopping, let feed = store.data.events[id]?.event, feed.feeder != me else { return "Remove this feed?" }
        return "Remove \(facts.name(feed.feeder))'s feed?"
    }

    // MARK: No feed running

    /// Start feed, two thirds of the width, and Pumping beside it (the user's choice, 24 Nov 2026,
    /// to save room on Home). At the accessibility text sizes they stack.
    private var idle: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8))
                                                  : AnyLayout(TileRow(shares: [2, 1], spacing: 8))
        return layout {
            startMenu
            // Asks Left, Right or Both and starts the pump then (`20-live-pumping.md`, PU3).
            PumpingMenu(me: me, babyID: babyID, stacked: !typeSize.isAccessibilitySize,
                        fillsHeight: !typeSize.isAccessibilitySize, finishPump: { finishingPump = PumpFinish(id: $0) },
                        openEarlier: { editor = .newPump })
        }
    }

    /// Start feed asks when first: Now, Just finished (started about 10 to 45 minutes ago) or
    /// Earlier (the form). The "Now" answers are what the feed is (`22-milk-type-at-start.md`,
    /// MT1 A): Left breast and Right breast ("Next" under the suggested side), then the milks, so
    /// a feed still starts in two taps. A bottle-only phone has the milks alone. The menu opens up
    /// from the button, with Now nearest the thumb.
    private var startMenu: some View {
        Menu {
            Section {
                if !bottleOnly {
                    // On that side at once, as Left just after "Now" did.
                    ForEach(BreastSide.allCases, id: \.self) { side in
                        let name = HomeText.breastStart(side)
                        let next = facts.nextSide == side
                        Button {
                            startFeed(bottle: nil, side: side)
                        } label: {
                            Text(name)
                            if next { Text("Next") }
                        }
                        .accessibilityLabel(next ? "\(name), next" : name)
                    }
                }
                // The made-up amount first; the feed starts at Start under it (MU1 B).
                Button("Expressed milk") { preparing = StartAmount(milk: .expressed, feedID: nil, openedAt: Date()) }
                Button("Formula") { preparing = StartAmount(milk: .formula, feedID: nil, openedAt: Date()) }
                // Saved as theirs at once, so a later change to "Who breastfeeds?" never moves it (4B).
                if bottleOnly, let parent = breastfeedFor {
                    Button("Breastfeed (\(parent.name))") { startFeed(bottle: nil, doneBy: parent.member) }
                }
            } header: {
                Text("Now")
            }
            Section {
                othersStartMenu
                Menu("Just finished") {
                    ForEach([10, 20, 30, 45], id: \.self) { minutes in
                        Button("Started about \(minutes) min ago") { logJustFinished(minutesAgo: minutes) }
                    }
                }
                Button("Earlier") { editor = .newFeed }
            }
        } label: {
            BigButtonLabel(title: "Start feed", prominent: true, mark: .bottle, fillsHeight: !typeSize.isAccessibilitySize)
        }
        .buttonStyle(PressStyle())
        .sensoryFeedback(.impact(weight: .medium), trigger: startTaps)
        .accessibilityLabel("Start feed")
        .accessibilityHint(bottleOnly ? "Asks the milk now, or just finished or earlier."
                                      : "Asks the side or the milk now, or just finished or earlier.")
    }

    /// "For Sam": the same answers, for a feed the other parent is giving. Saved as theirs at once
    /// (`doneBy`), so it shows and counts as theirs on both phones (`27-the-other-parents-feed.md`,
    /// OF1 B). The sides show on a bottle-only phone too, as that setting is about this parent;
    /// they go once "Who breastfeeds?" says it isn't them. Nothing until this phone has their name.
    @ViewBuilder
    private var othersStartMenu: some View {
        if let other = facts.otherMember, let name = facts.otherName {
            Menu("For \(name)") {
                if store.data.breastfeeder.map({ $0.member == other }) ?? true {
                    ForEach(BreastSide.allCases, id: \.self) { side in
                        Button {
                            startFeed(bottle: nil, side: side, doneBy: other)
                        } label: {
                            Text(HomeText.breastStart(side))
                            if facts.nextSide == side { Text("Next") }
                        }
                    }
                }
                Button("Expressed milk") {
                    preparing = StartAmount(milk: .expressed, feedID: nil, openedAt: Date(), doneBy: other)
                }
                Button("Formula") {
                    preparing = StartAmount(milk: .formula, feedID: nil, openedAt: Date(), doneBy: other)
                }
            }
        }
    }

    private func startFeed(bottle: MilkKind?, side: BreastSide? = nil, madeUp: Int? = nil, doneBy: MemberID? = nil) {
        startTaps += 1
        // No Undo bar here: the feed has a Stop button for as long as it runs.
        store.change {
            _ = $0.startFeed(babyID: babyID, side: side, bottle: bottle, madeUp: madeUp, doneBy: doneBy, by: me,
                             timeZoneID: TimeZone.current.identifier, now: Date())
        }
    }

    /// Where the made-up wheel starts: the last made-up amount of that milk (`lastMadeUpAmount`).
    private func startAmount(_ milk: MilkKind) -> Int {
        AmountWheel.start(lastMadeUpAmount(store.visible(babyID: babyID), babyID: babyID, milk: milk))
    }

    private func logJustFinished(minutesAgo: Int) {
        startTaps += 1
        let now = Date()
        let id = store.change {
            $0.add(kind: .feed, babyID: babyID, startedAt: now.addingTimeInterval(-Double(minutesAgo) * 60), endedAt: now,
                   payload: EventPayload(feed: FeedDetails()), by: me, timeZoneID: TimeZone.current.identifier, now: now)
        }
        detailsFor = id
        onUndo(UndoAction(message: "Feed logged") { undoAdd(id) })
    }

    // MARK: A feed running

    /// The same buttons whoever started the feed (Parent A, 23 Dec 2026,
    /// `27-the-other-parents-feed.md`, OF1 B): only Finish's name and Stop's question say whose it
    /// is. The hero says so too. Finish asks the details on the phone it was tapped on; the other
    /// parent's phone offers them only while there are none (`feedFinishedForMe`).
    private func duringFeed(_ feed: EventSnapshot) -> some View {
        let whose = feed.event.feeder == me ? nil : facts.name(feed.event.feeder)
        let current = feed.payload?.feed?.breast.last.flatMap { $0.durationSeconds == nil ? $0 : nil }
        let suggested = facts.nextSide
        let bottles = feed.payload?.feed?.bottles ?? []
        return VStack(spacing: 8) {
            if let preparing, preparing.feedID == feed.id {
                // Bottle during a feed: its made-up amount first, then the bottle (MU1 B).
                MadeUpStartPanel(milk: preparing.milk, start: startAmount(preparing.milk), confirmTitle: "Add") {
                    self.preparing = nil
                } confirm: { ml in
                    addBottle(preparing.milk, madeUp: ml)
                    self.preparing = nil
                }
            } else {
                let sides = !bottleOnly || store.data.isBreastfeed(feed)
                HStack(spacing: 8) {
                    // A bottle-only parent has no side buttons: the bottle was chosen at Start feed,
                    // and the hero shows it. A breastfeed shows them on any phone ("Breastfeed
                    // (Sam)", DD15).
                    if sides {
                        ForEach(BreastSide.allCases, id: \.self) { side in
                            SideButton(mark: .side(side), title: side == .left ? "Left" : "Right",
                                       selected: current?.side == side,
                                       hint: current == nil && suggested == side ? "suggested" : nil) {
                                guard current?.side != side else { return }
                                change(feed, message: "\(side == .left ? "Left" : "Right") side") {
                                    $0.switchSide(feed.id, to: side, by: me, now: Date())
                                }
                            }
                        }
                        // Goes once a bottle is added, so a second tap can't add it twice. A second
                        // bottle can be added after Finish.
                        if bottles.isEmpty {
                            SideButton(mark: .bottle, title: "Bottle", selected: false) { choosingBottle = true }
                        }
                    }
                    // A pump can start during a feed (Parent A, 15 Dec 2026): pumping one side while
                    // feeding on the other, or while a bottle is given, by either parent. Its card
                    // then sits at the top of Home.
                    if !typeSize.isAccessibilitySize {
                        PumpingMenu(me: me, babyID: babyID, sideButton: true,
                                    finishPump: { finishingPump = PumpFinish(id: $0) }, openEarlier: { editor = .newPump })
                    }
                }
                // At the largest text sizes, a row of its own, rather than four squeezed buttons.
                if typeSize.isAccessibilitySize {
                    PumpingMenu(me: me, babyID: babyID, finishPump: { finishingPump = PumpFinish(id: $0) },
                                openEarlier: { editor = .newPump })
                }
            }
            HStack(spacing: 8) {
                // For a feed started by mistake: removes it, after asking (the user's decision,
                // 15 Nov 2026). Narrower than Finish, so a sleepy tap lands on Finish.
                BigButton(title: "Stop · discard", prominent: false) { stopping = feed.id }
                    .frame(maxWidth: 150)
                    .accessibilityLabel("Stop and discard this feed")
                BigButton(title: whose.map { "Finish for \($0)" } ?? "Finish", prominent: true) {
                    change(feed, message: whose.map { "Feed finished for \($0)" } ?? "Feed finished") {
                        $0.finishFeed(feed.id, by: me, now: Date())
                    }
                    detailsFor = feed.id
                }
            }
        }
    }

    private func addBottle(_ milk: MilkKind, madeUp: Int) {
        guard let feed = facts.feedInProgress else { return }
        let me = me
        change(feed, message: milk == .formula ? "Formula bottle added" : "Expressed milk bottle added") {
            $0.addRunningBottle(feed.id, milk: milk, madeUp: madeUp, by: me, now: Date()) != nil
        }
    }

    // MARK: Undo

    /// Makes a change to a feed, with Undo putting back only what this change changed, so a change
    /// from the other phone in the meantime ("who did it", say) stays (Codex review, 21 Nov 2026).
    private func change(_ feed: EventSnapshot, message: String, _ body: @escaping (inout HouseholdData) -> Bool) {
        let before = store.data.events[feed.id]?.snapshot ?? feed
        store.change { _ = body(&$0) }
        let after = store.data.events[feed.id]?.snapshot ?? before
        let changed = EventSnapshot.changedFields(from: before, to: after)
        let me = me
        onUndo(UndoAction(message: message) {
            AppModel.shared.store.change { data in
                data.edit(before.id, by: me, now: Date()) { current in
                    for field in changed { current.copy(field, from: before) }
                }
            }
        })
    }

    /// Undo for a new feed: gone completely if it hasn't been sent yet, otherwise hidden. A sleep
    /// that Start feed ended runs again (`discardFeed`).
    /// Stop · discard, after its question: nothing when the feed was finished meanwhile.
    private func stopFeed(_ id: String) {
        let me = me
        store.change { data in
            data.discardRunningFeed(id, by: me, now: Date())
        }
    }

    private func undoAdd(_ id: String) {
        let me = me
        store.change { data in
            data.discardFeed(id, by: me, now: Date())
        }
        if detailsFor == id { detailsFor = nil }
    }
}

/// A bottle waiting for its made-up amount before it starts: a new feed's (`feedID` nil) or a
/// bottle's added to the running feed. A new feed's question goes after 10 minutes
/// (`StartAmountQuestion`).
struct StartAmount: Equatable {
    let milk: MilkKind
    let feedID: String?
    let openedAt: Date
    /// The other parent, for a feed started "For Sam".
    var doneBy: MemberID?
}

/// "How much formula made up?" before a bottle starts (`21-made-up-at-start.md`, MU1 B): the wheel
/// at the last made-up amount, Cancel, and Start (Add, for a bottle during a feed) with the amount.
/// The feed starts, or the bottle is added, only at that tap; Cancel starts nothing. Finish then
/// asks only "Any left in the bottle?" (`AmountQuestion` with the amount known, MU2 A).
struct MadeUpStartPanel: View {
    let milk: MilkKind
    let confirmTitle: String
    /// "Sam's feed", when it is being started for the other parent.
    let note: String?
    let cancel: () -> Void
    let confirm: (Int) -> Void
    @State private var ml: Int
    @Environment(\.dynamicTypeSize) private var typeSize

    init(milk: MilkKind, start: Int, confirmTitle: String, note: String? = nil, cancel: @escaping () -> Void,
         confirm: @escaping (Int) -> Void) {
        self.milk = milk
        self.confirmTitle = confirmTitle
        self.note = note
        self.cancel = cancel
        self.confirm = confirm
        _ml = State(initialValue: start)
    }

    var body: some View {
        let title = "How much \(HomeText.milkName(milk).lowercased()) made up?"
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                if let note { Text(note).feedText(.subheadline).foregroundStyle(Theme.text) }
                Text(title).feedText(.label).foregroundStyle(Theme.textMuted)
                AmountWheel(ml: $ml, label: title)
                    .frame(maxWidth: .infinity)
                    .background(Theme.background, in: RoundedRectangle(cornerRadius: Radius.smallButton))
            }
            // At the accessibility text sizes the two stack, as Home's other buttons do.
            let stacked = typeSize.isAccessibilitySize
            (stacked ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))) {
                BigButton(title: "Cancel", prominent: false, action: cancel)
                    .frame(maxWidth: stacked ? .infinity : 120)
                    .accessibilityLabel(confirmTitle == "Start" ? "Cancel, start nothing" : "Cancel, add no bottle")
                    .accessibilityIdentifier("startAmountCancel")
                BigButton(title: confirmTitle, prominent: true, mark: .bottle, amount: "\(ml) ml") { confirm(ml) }
                    .accessibilityLabel("\(confirmTitle), \(ml) millilitres made up")
                    .accessibilityIdentifier("startAmountConfirm")
            }
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Radius.tile))
    }
}

/// After Finish, or after logging a finished feed: add sides and bottles, and bottle amounts.
struct FeedDetailsPanel: View {
    let feed: EventSnapshot
    let me: MemberID
    /// True on a bottle-only parent's phone: no side buttons.
    var bottleOnly = false
    var note: String?
    /// Called with each detail added here.
    var edited: () -> Void = {}
    let done: () -> Void

    private var store: HouseholdStore { AppModel.shared.store }

    var body: some View {
        let choices = DetailChoices(feed.payload?.feed ?? FeedDetails(), bottleOnly: bottleOnly)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                Text("This feed").feedText(.label).foregroundStyle(Theme.textMuted)
                if let note {
                    Text(note).feedText(.subheadline).foregroundStyle(Theme.textMuted)
                }
                FeedChips(snapshot: feed)
            }
            if !choices.sides.isEmpty || !choices.milks.isEmpty {
                question(bottleOnly ? "Which bottle?" : "Add to this feed") {
                    if !choices.sides.isEmpty {
                        HStack(spacing: 8) {
                            ForEach(choices.sides, id: \.self) { side in
                                ChoiceChip(mark: .side(side), title: side == .left ? "Left" : "Right",
                                           spoken: "Add the \(side == .left ? "left" : "right") side") {
                                    edit { $0.breast.append(BreastSegment(side: side)) }
                                }
                            }
                        }
                    }
                    if !choices.milks.isEmpty {
                        HStack(spacing: 8) {
                            ForEach(choices.milks, id: \.self) { milk in
                                ChoiceChip(mark: .bottle, title: HomeText.milkName(milk),
                                           spoken: milk == .formula ? "Add a formula bottle" : "Add an expressed milk bottle") {
                                    edit { $0.bottles.append(Bottle(milk: milk)) }
                                }
                            }
                        }
                    }
                }
            }
            // One bottle at a time, so the panel holds one wheel. "How much made up?", then "Any
            // left in the bottle?" (FP5 of `18-feeds-per-kilo.md`); the two amounts are saved together.
            if let bottle = choices.unmeasured.first {
                let babyID = feed.event.babyID
                let last = lastMadeUpAmount(store.visible(babyID: babyID), babyID: babyID, milk: bottle.milk)
                AmountQuestion(milk: bottle.milk, madeUp: bottle.madeUpML, start: AmountWheel.start(last), done: done) {
                    setAmounts(bottle.id, madeUp: $0, left: $1)
                }
                .id(bottle.id)
            } else {
                BigButton(title: "Done", prominent: true, action: done)
            }
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Radius.tile))
        // Or the other parent answered on their phone, before this panel opened or since.
        .onChange(of: choices.isComplete || feed.detailsAnswered(byOtherThan: me), initial: true) { _, complete in
            if complete { done() }
        }
        .onChange(of: feed.detailsStamp) { _, stamp in
            if let stamp, stamp.by != me, feed.detailsGiven { done() }
        }
    }

    /// A question as a small label, then its answers as big chips.
    private func question<Answers: View>(_ title: String, @ViewBuilder answers: () -> Answers) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).feedText(.label).foregroundStyle(Theme.textMuted)
            answers()
        }
    }

    private func edit(_ change: @escaping (inout FeedDetails) -> Void) {
        edited()
        let me = me
        store.change { data in
            data.edit(feed.id, by: me, now: Date()) { snapshot in
                var details = snapshot.payload?.feed ?? FeedDetails()
                change(&details)
                snapshot.payload?.feed = details
            }
        }
    }

    /// Saves the made-up amount and what was left together: the amount taken is the difference
    /// (`FeedDetails.setAmounts`, one rule with the watch and Siri).
    private func setAmounts(_ bottleID: String, madeUp: Int, left: Int) {
        edit { details in
            details.setAmounts(bottleID: bottleID, madeUp: madeUp, left: left)
        }
    }
}

/// A bottle's amounts after a feed (Parent A's choice FP5 B, 29 Nov 2026, `18-feeds-per-kilo.md`):
/// "How much made up?" on the wheel, then "Any left in the bottle?": "All gone" saves it all as
/// taken; "Some left" opens "How much left?" and Save ("took 90 ml"). Nothing is saved until one of
/// those, so a bottle never gets one amount without the other (Codex review of the plan, 4). Done
/// closes the panel with no amount, as before. A made-up amount already saved (asked when the feed
/// started, `21-made-up-at-start.md`, MU2 A) starts at that question.
private struct AmountQuestion: View {
    let milk: MilkKind
    let savedMadeUp: Int?
    let done: () -> Void
    let save: (_ madeUp: Int, _ left: Int) -> Void
    /// The made-up wheel.
    @State private var ml: Int
    /// The made-up amount chosen, once Next is tapped.
    @State private var chosen: Int?
    @State private var someLeft = false
    @State private var left = 30

    init(milk: MilkKind, madeUp: Int?, start: Int, done: @escaping () -> Void, save: @escaping (Int, Int) -> Void) {
        self.milk = milk
        savedMadeUp = madeUp
        self.done = done
        self.save = save
        _ml = State(initialValue: madeUp ?? start)
        _chosen = State(initialValue: madeUp)
    }

    var body: some View {
        if let madeUp = chosen {
            anyLeft(madeUp)
        } else {
            madeUpWheel
        }
    }

    private var madeUpWheel: some View {
        let title = "How much \(HomeText.milkName(milk).lowercased()) made up?"
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                Text(title).feedText(.label).foregroundStyle(Theme.textMuted)
                AmountWheel(ml: $ml, label: title)
                    .frame(maxWidth: .infinity)
                    .background(Theme.background, in: RoundedRectangle(cornerRadius: Radius.smallButton))
            }
            HStack(spacing: 8) {
                BigButton(title: "Done", prominent: false, action: done)
                    .frame(maxWidth: 120)
                    .accessibilityLabel("Done, with no amount")
                BigButton(title: "Next", prominent: true, mark: .bottle, amount: "\(ml) ml") {
                    chosen = ml
                    left = min(30, ml)
                }
                .accessibilityLabel("\(ml) millilitres made up. Next")
                .accessibilityIdentifier("madeUpNext")
            }
        }
    }

    private func anyLeft(_ madeUp: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // The made-up amount, with a way back to change it.
            Button {
                chosen = nil
                someLeft = false
            } label: {
                HStack {
                    Text("Made up").feedText(.subheadline)
                    Spacer()
                    Text("\(madeUp) ml").feedText(.subheadline).monospacedDigit()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.textMuted)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: Radius.smallButton))
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Made up, \(madeUp) millilitres")
            .accessibilityHint("Changes the amount made up")
            if someLeft {
                let title = "How much left?"
                VStack(alignment: .leading, spacing: 7) {
                    Text(title).feedText(.label).foregroundStyle(Theme.textMuted)
                    LeftWheel(left: $left, madeUp: madeUp, label: title)
                        .frame(maxWidth: .infinity)
                        .background(Theme.background, in: RoundedRectangle(cornerRadius: Radius.smallButton))
                }
                HStack(spacing: 8) {
                    BigButton(title: "Done", prominent: false, action: done)
                        .frame(maxWidth: 120)
                        .accessibilityLabel("Done, with no amount")
                    BigButton(title: "Save", prominent: true, mark: .bottle, amount: "took \(madeUp - left) ml") { save(madeUp, left) }
                        .accessibilityLabel("Save: \(left) millilitres left, \(madeUp - left) taken")
                        .accessibilityIdentifier("leftSave")
                }
            } else {
                Text("Any left in the bottle?").feedText(.label).foregroundStyle(Theme.textMuted)
                HStack(spacing: 8) {
                    // No amount on the button: the "Made up" row above says it, and with it the
                    // words were cut off on a phone (30 Nov 2026).
                    BigButton(title: "All gone", prominent: true, mark: .bottle) { save(madeUp, 0) }
                        .accessibilityLabel("All gone: \(madeUp) millilitres taken")
                        .accessibilityIdentifier("allGone")
                    BigButton(title: "Some left", prominent: false) { someLeft = true }
                        .accessibilityIdentifier("someLeft")
                }
            }
        }
    }
}

/// "How much left?": every 5 ml from 5 up to what was made up (and that amount itself, when it
/// isn't a step), so what was left can never be more than went in.
struct LeftWheel: View {
    @Binding var left: Int
    let madeUp: Int
    let label: String

    static func amounts(madeUp: Int) -> [Int] {
        var amounts = Array(stride(from: AmountWheel.step, through: madeUp, by: AmountWheel.step))
        if madeUp > 0, !amounts.contains(madeUp) { amounts.append(madeUp) }
        return amounts.isEmpty ? [madeUp] : amounts
    }

    var body: some View {
        Picker(label, selection: $left) {
            ForEach(Self.amounts(madeUp: madeUp), id: \.self) { amount in
                Text("\(amount) ml").feedText(.body)
            }
        }
        .pickerStyle(.wheel)
        .frame(height: 130)
        .clipped()
        .onAppear { left = Self.amounts(madeUp: madeUp).last { $0 <= left } ?? Self.amounts(madeUp: madeUp)[0] }
    }
}

/// A large, easy target for one hand in the dark (DESIGN.md, "Big button"): `primary` for the
/// main action, `surface` for the soft one, with a Fredoka label and an optional feed shape.
struct BigButton: View {
    let title: String
    let prominent: Bool
    var hint: String?
    var mark: FeedMark?
    /// A number after the title ("30 ml"), in SF Pro Rounded: never a number in Fredoka.
    var amount: String?
    /// The shape above the title, for a narrow button (Pumping beside Start feed).
    var stacked = false
    var fillsHeight = false
    let action: () -> Void
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            BigButtonLabel(title: title, prominent: prominent, hint: hint, mark: mark, amount: amount, stacked: stacked,
                           fillsHeight: fillsHeight)
        }
        .buttonStyle(PressStyle())
        .sensoryFeedback(.impact(weight: .medium), trigger: taps)
    }
}

/// The look of a big button, also used as the label of Start feed's menu.
struct BigButtonLabel: View {
    let title: String
    let prominent: Bool
    var hint: String?
    var mark: FeedMark?
    var amount: String?
    var stacked = false
    /// Takes the full height offered, so buttons side by side match the tallest.
    var fillsHeight = false

    var body: some View {
        let foreground = prominent ? Theme.onPrimary : Theme.text
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 10))
        VStack(spacing: 2) {
            layout {
                if let mark {
                    FeedMarkView(mark, size: stacked ? 20 : 24, relativeTo: .title3, colour: foreground)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .feedText(.button)
                    // Two lines at the biggest text sizes, rather than cutting a word off.
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.75)
                if let amount {
                    Text(amount)
                        .feedText(.total)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            if let hint {
                Text(hint).feedText(.small)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, minHeight: 60, maxHeight: fillsHeight ? .infinity : nil)
        .foregroundStyle(foreground)
        .background(prominent ? Theme.primary : Theme.surface, in: RoundedRectangle(cornerRadius: Radius.tile))
        .contentShape(RoundedRectangle(cornerRadius: Radius.tile))
    }
}

/// Left, Right and Bottle during a feed (DESIGN.md, "Side buttons"): 64 points tall, the shape
/// above the label. The side being fed fills with the breast colour.
struct SideButton: View {
    let mark: FeedMark
    let title: String
    let selected: Bool
    var hint: String?
    let action: () -> Void
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            SideButtonLabel(mark: mark, title: title, selected: selected, hint: hint)
        }
        .buttonStyle(PressStyle())
        .sensoryFeedback(.impact(weight: .medium), trigger: taps)
        .accessibilityLabel(hint.map { "\(title), \($0)" } ?? title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A side button's look: the mark over the word, on the surface (or filled when chosen). Also the
/// Pumping menu's beside a running feed (`PumpingMenu`, `sideButton`).
struct SideButtonLabel: View {
    let mark: FeedMark
    let title: String
    var selected = false
    var hint: String?
    @Environment(\.look) private var look

    var body: some View {
        let fill = selected ? (mark == .bottle ? Theme.bottle : Theme.breast) : Theme.surface
        // Dark letters on the pink by day; the night text colour at night (DESIGN.md mockup).
        let foreground = selected ? (look == .night ? Theme.text : Theme.onPrimary) : Theme.text
        VStack(spacing: 2) {
            FeedMarkView(mark, size: 22, relativeTo: .title3, colour: selected ? foreground : nil)
                .accessibilityHidden(true)
            Text(title)
                .feedText(.tileValue)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let hint {
                Text(hint).feedText(.small).foregroundStyle(selected ? foreground : Theme.textMuted)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, minHeight: 64)
        .foregroundStyle(foreground)
        .background(fill, in: RoundedRectangle(cornerRadius: Radius.tile))
        .contentShape(RoundedRectangle(cornerRadius: Radius.tile))
    }
}

/// An answer in the details panel ("Formula", "60 ml"): a big chip in the background colour,
/// so it reads as a hole in the panel, at least 48 points tall.
struct ChoiceChip: View {
    let mark: FeedMark?
    let title: String
    var spoken: String?
    let action: () -> Void
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            HStack(spacing: 6) {
                if let mark {
                    FeedMarkView(mark, size: 18, relativeTo: .subheadline)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .feedText(.smallButton)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: Radius.smallButton))
            .contentShape(RoundedRectangle(cornerRadius: Radius.smallButton))
        }
        .buttonStyle(PressStyle())
        .foregroundStyle(Theme.text)
        .sensoryFeedback(.selection, trigger: taps)
        .accessibilityLabel(spoken ?? title)
    }
}
