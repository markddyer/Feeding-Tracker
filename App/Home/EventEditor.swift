import FeedingCore
import SwiftUI

/// Logs an earlier feed or a pumping session, or corrects one already logged.
///
/// A correction saves only the parts changed here, put onto the newest copy. So if the other
/// phone changed something else in the meantime, that change stays.
struct EventEditor: View {
    enum Mode: Hashable, Identifiable {
        case newFeed
        case newPump
        case edit(id: String)

        var id: Self { self }
    }

    let mode: Mode
    let me: MemberID
    let babyID: String

    @Environment(\.dismiss) private var dismiss
    @AppStorage(FeedingStyle.storageKey) private var feedingStyle = ""
    @State private var draft: EventSnapshot
    @State private var finished: Bool
    /// A parent tapped in "Who did it" (DD8); nil until then.
    @State private var pickedDoneBy: MemberID?
    /// Who the entry counted for when the editor opened (nil for a new one).
    private let storedDoneBy: WhoDidIt.Answer?
    /// The bottle whose amount wheel is open.
    @State private var openBottle: String?
    private let original: EventSnapshot

    init(mode: Mode, me: MemberID, babyID: String) {
        self.mode = mode
        self.me = me
        self.babyID = babyID
        let now = Date()
        let snapshot: EventSnapshot
        switch mode {
        case .edit(let id):
            snapshot = AppModel.shared.store.data.events[id]?.snapshot ?? Self.blank(.feed, babyID: babyID, me: me, now: now)
        case .newFeed:
            snapshot = Self.blank(.feed, babyID: babyID, me: me, now: now)
        case .newPump:
            // "Earlier pump…" (`20-live-pumping.md`, PU1): one just over, for the 20 minutes up to
            // now (no longer 30 to 10 minutes before).
            var pump = Self.blank(.pump, babyID: babyID, me: me, now: now)
            pump.event.startedAt = now.addingTimeInterval(-20 * 60)
            pump.event.endedAt = now
            pump.payload = EventPayload(pump: PumpDetails(side: .both))
            snapshot = pump
        }
        original = snapshot
        _draft = State(initialValue: snapshot)
        _finished = State(initialValue: snapshot.event.endedAt != nil)
        if case .edit(let id) = mode {
            storedDoneBy = AppModel.shared.store.data.whoDidIt(babyID: babyID, now: now).doneBy(id)
        } else {
            storedDoneBy = nil
        }
    }

    private static func blank(_ kind: EventKind, babyID: String, me: MemberID, now: Date) -> EventSnapshot {
        let start = now.addingTimeInterval(-30 * 60)
        return EventSnapshot(
            event: Event(id: "draft", babyID: babyID, kind: kind, startedAt: start, endedAt: start.addingTimeInterval(20 * 60),
                         timeZoneID: TimeZone.current.identifier, loggedBy: me, createdAt: now, modifiedAt: now),
            payload: EventPayload(feed: kind == .feed ? FeedDetails() : nil))
    }

    private var isPump: Bool { draft.event.kind == .pump }

    var body: some View {
        NavigationStack {
            Form {
                timesSection
                if isPump {
                    pumpSection
                } else {
                    // A bottle-only parent sees sides only on a breastfeed: one that already has
                    // them, or "Breastfeed (Sam)" (DD15).
                    if feedingStyle != FeedingStyle.bottleOnly.rawValue || AppModel.shared.store.data.isBreastfeed(original) {
                        breastSection
                    }
                    bottlesSection
                }
                whoSection
                if case .edit(let id) = mode, let copy = copy(of: id) {
                    loggedTwiceSection(id: id, copy: copy)
                }
                // The NHS link, before Note and Delete (AI insights step 4, design D18 A).
                let subject: NHSLinkSubject = isPump ? .pump : .feed
                if !NHSLinks.passages(subject).isEmpty {
                    Section { NHSLinkRow(subject: subject, inForm: true) }
                        .listRowBackground(NHSLinkBox(cornerRadius: 0))
                }
                Section {
                    TextField("Optional", text: Binding {
                        draft.payload?.note ?? ""
                    } set: {
                        draft.payload?.note = $0.isEmpty ? nil : $0
                    }, axis: .vertical)
                } header: {
                    header("Note")
                }
                .listRowBackground(Theme.surface)
                if case .edit = mode {
                    Section {
                        if draft.event.deletedAt == nil {
                            Button("Delete", role: .destructive) { save { $0.event.deletedAt = Date() } }
                        } else {
                            Button("Bring back") { save { $0.event.deletedAt = nil } }
                        }
                    }
                    .listRowBackground(Theme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .foregroundStyle(Theme.text)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // The title in Fredoka, like every screen title (DESIGN.md).
                ToolbarItem(placement: .principal) {
                    Text(title).feedText(.dayHeading).accessibilityAddTraits(.isHeader)
                }
                // The text colour, not coral: coral text on cream is hard to read.
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.tint(Theme.text) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(problem != nil).tint(Theme.text)
                }
            }
        }
    }

    private var title: String {
        switch mode {
        case .newFeed: "Earlier feed"
        case .newPump: "Earlier pump"
        case .edit: isPump ? "Pumping" : "Feed"
        }
    }

    /// Why Save is off, if it is.
    private var problem: String? {
        if draft.event.startedAt > Date().addingTimeInterval(60) { return "The start is in the future." }
        if finished, let end = draft.event.endedAt, end < draft.event.startedAt { return "The end is before the start." }
        return nil
    }

    // MARK: Sections

    private var timesSection: some View {
        Section {
            DatePicker("Started", selection: $draft.event.startedAt, in: ...Date().addingTimeInterval(60))
            Toggle("Finished", isOn: $finished)
                // Turned on for an entry still running (a running pump, say): it ends now, as its
                // Finish would, and the time below can then be moved (review, 30 Nov 2026).
                .onChange(of: finished) { _, isOn in
                    if isOn, draft.event.endedAt == nil {
                        draft.event.endedAt = max(Date(), draft.event.startedAt)
                    }
                }
            if finished {
                DatePicker("Ended", selection: Binding {
                    draft.event.endedAt ?? draft.event.startedAt.addingTimeInterval(20 * 60)
                } set: {
                    draft.event.endedAt = $0
                }, in: draft.event.startedAt...)
            }
        } header: {
            header("Time")
        } footer: {
            if let problem { Text(problem).feedText(.subheadline).foregroundStyle(Theme.notice) }
        }
        .listRowBackground(Theme.surface)
    }

    /// The other phone's copy of this feed, when both phones logged it and the screens show it
    /// once (the user's choice, 15 Nov 2026).
    private func copy(of id: String) -> EventSnapshot? {
        let data = AppModel.shared.store.data
        return data.duplicatePairs(babyID: babyID).first { $0.kept == id }.flatMap { data.events[$0.duplicate]?.snapshot }
    }

    /// "Logged on both phones": the copy's details, and "These were 2 separate feeds" to show both
    /// again.
    private func loggedTwiceSection(id: String, copy: EventSnapshot) -> some View {
        let zone = AppModel.shared.store.data.householdSettings.timeZone
        let who = RowPerson(copy.event.loggedBy).spoken
        let time = copy.event.startedAt.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone))
        return Section {
            Text("\(who.capitalizedFirst) also logged it, at \(time).")
                .feedText(.subheadline)
            FeedChips(snapshot: copy, detailed: true)
            SeparateEntriesButton(kind: .feed) {
                AppModel.shared.store.change { $0.markDistinct(id, copy.id, by: me, now: Date()) }
            }
        } header: {
            header("Logged on both phones")
        } footer: {
            Text("It shows once in History and the totals. Alerts are not affected.")
                .foregroundStyle(Theme.textMuted)
        }
        .listRowBackground(Theme.surface)
    }

    /// A section's small upper-case label, as on the tiles.
    private func header(_ title: String) -> some View {
        Text(title).feedText(.label).foregroundStyle(Theme.textMuted)
    }

    /// A shape and a value on a row: "◐ Left · 12 min".
    private func shapeRow(_ mark: FeedMark, _ name: String, _ value: String?, unset: String) -> some View {
        HStack(spacing: 8) {
            FeedMarkView(mark, size: 18, relativeTo: .body)
            Text(name)
            Spacer(minLength: 4)
            Text(value ?? unset)
                .foregroundStyle(value == nil ? Theme.textMuted : Theme.text)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(value ?? unset)")
    }

    /// "Add left", "Add formula": a shape and words on a small button in the background colour.
    private func addButton(_ mark: FeedMark, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                FeedMarkView(mark, size: 16, relativeTo: .subheadline)
                    .accessibilityHidden(true)
                Text(title)
                    .feedText(.smallButton)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: Radius.smallButton))
            .contentShape(RoundedRectangle(cornerRadius: Radius.smallButton))
        }
        .buttonStyle(PressStyle())
        .foregroundStyle(Theme.text)
    }

    private var breastSection: some View {
        Section {
            ForEach(Array((draft.payload?.feed?.breast ?? []).enumerated()), id: \.element.id) { index, segment in
                Stepper(value: Binding {
                    (draft.payload?.feed?.breast[index].durationSeconds ?? 0) / 60
                } set: { minutes in
                    draft.payload?.feed?.breast[index].durationSeconds = minutes == 0 ? nil : minutes * 60
                }, in: 0...90) {
                    let minutes = (segment.durationSeconds ?? 0) / 60
                    shapeRow(.side(segment.side), segment.side == .left ? "Left" : "Right",
                             minutes == 0 ? nil : "\(minutes) min", unset: "time not set")
                }
            }
            .onDelete { draft.payload?.feed?.breast.remove(atOffsets: $0) }
            HStack(spacing: 8) {
                addButton(.side(.left), "Add left") { draft.payload?.feed?.breast.append(BreastSegment(side: .left)) }
                addButton(.side(.right), "Add right") { draft.payload?.feed?.breast.append(BreastSegment(side: .right)) }
            }
        } header: {
            header("Breast")
        }
        .listRowBackground(Theme.surface)
    }

    private var bottlesSection: some View {
        Section {
            ForEach(Array((draft.payload?.feed?.bottles ?? []).enumerated()), id: \.element.id) { index, bottle in
                // Tap the row for the amount wheel, as for a time in Calendar. One row per bottle,
                // so a swipe still deletes the whole bottle.
                VStack(spacing: 0) {
                    Button {
                        openAmount(bottle)
                    } label: {
                        shapeRow(.bottle, HomeText.milkName(bottle.milk, short: true), HomeText.bottleAmount(bottle), unset: "amount not set")
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(openBottle == bottle.id ? "Closes the amount wheel" : "Opens the amount wheel")
                    if openBottle == bottle.id {
                        bottleWheels(bottle, index: index)
                    }
                }
            }
            .onDelete { draft.payload?.feed?.bottles.remove(atOffsets: $0) }
            HStack(spacing: 8) {
                addButton(.bottle, "Add expressed") { addBottle(.expressed) }
                addButton(.bottle, "Add formula") { addBottle(.formula) }
            }
        } header: {
            header("Bottles")
        }
        .listRowBackground(Theme.surface)
    }

    /// A bottle's wheels (FP5 of `18-feeds-per-kilo.md`). With a made-up amount: "Made up" and
    /// "Left" side by side, the amount taken being the difference (0 kept); on a running feed,
    /// "Made up" alone, as what was left comes after Finish (`21-made-up-at-start.md`). Without one:
    /// today's single wheel for the amount taken, and "Add how much was made up". The wheels' "Not
    /// set" takes an amount off again.
    @ViewBuilder
    private func bottleWheels(_ bottle: Bottle, index: Int) -> some View {
        let milk = HomeText.milkName(bottle.milk).lowercased()
        if let madeUp = bottle.madeUpML {
            HStack(spacing: 8) {
                VStack(spacing: 2) {
                    Text("Made up").feedText(.label).foregroundStyle(Theme.textMuted)
                    AmountWheel(ml: Binding {
                        madeUp
                    } set: { newMadeUp in
                        guard var bottles = draft.payload?.feed?.bottles, bottles.indices.contains(index) else { return }
                        if newMadeUp == 0 {
                            // Made-up amount taken off: the amount taken stays as it was.
                            bottles[index].madeUpML = nil
                        } else if bottles[index].ml == nil {
                            // No amount taken yet (a running feed, or Finish not answered): it stays so.
                            bottles[index].madeUpML = newMadeUp
                        } else {
                            // What was left stays, within the new amount.
                            let left = min(bottles[index].leftML ?? 0, newMadeUp)
                            bottles[index].madeUpML = newMadeUp
                            bottles[index].ml = newMadeUp - left
                        }
                        draft.payload?.feed?.bottles = bottles
                    }, label: "Amount of \(milk) made up", allowsNotSet: true)
                }
                if finished {
                    VStack(spacing: 2) {
                        Text("Left").feedText(.label).foregroundStyle(Theme.textMuted)
                        Picker("Amount of \(milk) left", selection: Binding {
                            bottle.ml == nil ? Self.leftNotSet : bottle.leftML ?? 0
                        } set: { left in
                            draft.payload?.feed?.bottles[index].ml = left == Self.leftNotSet ? nil : madeUp - min(left, madeUp)
                        }) {
                            // "Not set" while the amount taken isn't known (asked at Finish). The
                            // bottle's own amount left too, when it isn't a step (Siri takes any).
                            let steps = Array(Set([0] + LeftWheel.amounts(madeUp: madeUp) + [bottle.leftML ?? 0])).sorted()
                            ForEach((bottle.ml == nil ? [Self.leftNotSet] : []) + steps, id: \.self) { amount in
                                Text(amount == Self.leftNotSet ? "Not set" : amount == 0 ? "None" : "\(amount) ml").feedText(.body)
                            }
                        }
                        .pickerStyle(.wheel)
                        .frame(height: 130)
                        .clipped()
                    }
                }
            }
        } else {
            AmountWheel(ml: Binding {
                draft.payload?.feed?.bottles[index].ml ?? 0
            } set: { ml in
                draft.payload?.feed?.bottles[index].ml = ml == 0 ? nil : ml
            }, label: "Amount of \(milk)", allowsNotSet: true)
            Button {
                let data = AppModel.shared.store.data
                let last = lastMadeUpAmount(data.visibleSnapshots(babyID: babyID), babyID: babyID, milk: bottle.milk)
                // Never less than was taken, so what was left starts at the difference.
                let madeUp = max(AmountWheel.start(last), bottle.ml ?? 0)
                draft.payload?.feed?.bottles[index].madeUpML = madeUp
                // A finished feed's bottle with no amount yet is taken as all gone; a running
                // feed's waits for Finish.
                if finished, draft.payload?.feed?.bottles[index].ml == nil { draft.payload?.feed?.bottles[index].ml = madeUp }
            } label: {
                Label("Add how much was made up", systemImage: "plus.circle")
                    .feedText(.subheadline)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.text)
            .accessibilityIdentifier("addMadeUp")
        }
    }

    /// The Left wheel's "Not set": the amount taken isn't known yet.
    private static let leftNotSet = -1

    /// A new bottle, with its amount wheel open.
    private func addBottle(_ milk: MilkKind) {
        let bottle = Bottle(milk: milk)
        draft.payload?.feed?.bottles.append(bottle)
        openAmount(bottle)
    }

    /// Opens or closes a bottle's amount wheel. A bottle with no amount starts at the last amount
    /// of that milk; the wheel's "Not set" row takes it off again.
    private func openAmount(_ bottle: Bottle) {
        withAnimation {
            if openBottle == bottle.id {
                openBottle = nil
                return
            }
            openBottle = bottle.id
            guard bottle.ml == nil,
                  let index = draft.payload?.feed?.bottles.firstIndex(where: { $0.id == bottle.id }) else { return }
            let data = AppModel.shared.store.data
            let last = lastBottleAmount(data.visibleSnapshots(babyID: babyID), babyID: babyID, milk: bottle.milk)
            draft.payload?.feed?.bottles[index].ml = AmountWheel.start(last)
        }
    }

    private var pumpSection: some View {
        let side = draft.payload?.pump?.side ?? .both
        return Section {
            Picker("Side", selection: Binding {
                side
            } set: { newSide in
                // The hidden side's amount goes only on Save, so a look at Left and back to Both
                // loses nothing.
                draft.payload?.pump?.side = newSide
            }) {
                Text("Left").tag(PumpSide.left)
                Text("Right").tag(PumpSide.right)
                Text("Both").tag(PumpSide.both)
            }
            .pickerStyle(.segmented)
            if side != .right { mlStepper("Left", \.leftML) }
            if side != .left { mlStepper("Right", \.rightML) }
            if side == .both {
                // Both sides together, as History shows it (Parent A, 18 Dec 2026).
                let total = draft.payload?.pump?.totalML ?? 0
                shapeRow(.pump, "Total", total > 0 ? "\(total) ml" : nil, unset: "not set")
            }
        } header: {
            header("Pumping")
        }
        .listRowBackground(Theme.surface)
    }

    private func mlStepper(_ label: String, _ keyPath: WritableKeyPath<PumpDetails, Int?>) -> some View {
        let value = draft.payload?.pump?[keyPath: keyPath]
        return Stepper(value: Binding {
            value ?? 0
        } set: { ml in
            draft.payload?.pump?[keyPath: keyPath] = ml == 0 ? nil : ml
            // An amount means the pump is over: a running one ends now ("Finished", above, can be
            // turned off again). Left running, its card stayed on Home, and "Later" or Stop ·
            // discard there took the amounts away (30 Dec 2026).
            if ml > 0, !finished, draft.event.isRunningPump(at: Date()) { finished = true }
        }, in: 0...400, step: 10) {
            shapeRow(.pump, label, value.map { "\($0) ml" }, unset: "not set")
        }
    }

    /// "Who did it" (DD8): a parent's choice, else the saved one, else the starting rule on the
    /// details as they are now (a breastfeed counts for who breastfeeds).
    @ViewBuilder
    private var whoSection: some View {
        let sides = ShareSides.current()
        if sides.right != nil {
            let shown = pickedDoneBy.map { WhoDidIt.Answer(member: $0, saved: true) }
                ?? (storedDoneBy?.saved == true ? storedDoneBy
                    : WhoDidIt.answer(for: draft, breastfeeder: AppModel.shared.store.data.breastfeeder))
            Section {
                WhoDidItPicker(sides: sides, shown: shown) { pickedDoneBy = $0 }
            } header: {
                header(EditorWhoText.doneBy)
            } footer: {
                Text(EditorWhoText.loggedBy(RowPerson(draft.event.loggedBy).name))
                    .feedText(.subheadline)
                    .foregroundStyle(Theme.textMuted)
            }
            .listRowBackground(Theme.surface)
        }
    }

    // MARK: Saving

    private func save(_ lastChange: ((inout EventSnapshot) -> Void)? = nil) {
        var final = draft
        if !finished { final.event.endedAt = nil }
        // A side taken off in the form takes its amount with it. An amount the form never showed
        // (saved on a side the pump wasn't on, by an older build) stays.
        if let pump = final.payload?.pump, let was = original.payload?.pump {
            if pump.side == .left, was.side != .left || was.rightML == nil { final.payload?.pump?.rightML = nil }
            if pump.side == .right, was.side != .right || was.leftML == nil { final.payload?.pump?.leftML = nil }
        }
        lastChange?(&final)
        let store = AppModel.shared.store
        let me = me
        switch mode {
        case .newFeed, .newPump:
            store.change {
                $0.add(kind: final.event.kind, babyID: babyID, startedAt: final.event.startedAt, endedAt: final.event.endedAt,
                       payload: final.payload ?? EventPayload(), by: me, doneBy: pickedDoneBy,
                       timeZoneID: TimeZone.current.identifier, now: Date())
            }
        case .edit(let id):
            let changed = EventSnapshot.changedFields(from: original, to: final)
            let doer = pickedDoneBy
            store.change {
                let original = original
                $0.edit(id, by: me, now: Date()) { current in
                    for field in changed {
                        if field == .bottles, current.payload?.feed != nil {
                            // Bottle by bottle, so the other phone's change made meanwhile stays
                            // (Codex review of `18-feeds-per-kilo.md`, 3).
                            let now = current.payload?.feed?.bottles ?? []
                            current.payload?.feed?.bottles = FeedDetails.bottlesAfterEdit(
                                original: original.payload?.feed?.bottles ?? [], draft: final.payload?.feed?.bottles ?? [],
                                current: now)
                        } else if field == .pump, let was = original.payload?.pump, let mine = final.payload?.pump,
                                  let now = current.payload?.pump {
                            // Part by part too: amounts that came while the form was open stay.
                            current.payload?.pump = PumpDetails.afterEdit(original: was, draft: mine, current: now)
                        } else {
                            current.copy(field, from: final)
                        }
                    }
                }
                if let doer { $0.setDoneBy(id, to: doer, by: me, now: Date()) }
            }
        }
        dismiss()
    }
}
