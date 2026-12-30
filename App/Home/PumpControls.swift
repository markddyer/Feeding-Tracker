import FeedingCore
import SwiftUI

// Live pumping (`docs/planning/20-live-pumping.md`): the Pumping button asks Left, Right or Both
// and starts the pump then (PU3), with "Earlier pump…" for one already over (PU1); a running pump
// shows as a card at the top of Home on both phones, where it changes side, finishes with each
// side's amount (PU2) or is discarded.

/// The Pumping button: a menu, as Start feed's. While this parent's pump runs, it offers Finish.
struct PumpingMenu: View {
    let me: MemberID
    let babyID: String
    var stacked = false
    var fillsHeight = false
    /// Drawn as a side button, beside Left, Right and Bottle while this parent's feed runs, so a
    /// pump can start during a feed (Parent A, 15 Dec 2026).
    var sideButton = false
    /// Opens Finish for the pump with this ID, and the form for a pump already over. Both sheets
    /// belong to `FeedControls`, never to this button: it goes when a feed starts or ends, on either
    /// phone, and a sheet of its own then closed with what the parent had entered (30 Dec 2026).
    let finishPump: (String) -> Void
    let openEarlier: () -> Void
    @State private var taps = 0

    private var store: HouseholdStore { AppModel.shared.store }

    var body: some View {
        let data = store.data
        let mine = data.pumpsInProgress(babyID: babyID, now: Date()).last { data.pumper($0) == me }
        Menu {
            if let mine {
                Button("Finish pumping") { finishPump(mine.id) }
            } else {
                Section {
                    ForEach(PumpSide.allCases, id: \.self) { side in
                        Button(PumpText.side(side)) { start(side) }
                    }
                } header: {
                    Text("Start now")
                }
            }
            Section {
                Button("Earlier pump…") { openEarlier() }
            }
        } label: {
            if sideButton {
                SideButtonLabel(mark: .pump, title: "Pumping")
            } else {
                BigButtonLabel(title: "Pumping", prominent: false, mark: .pump, stacked: stacked, fillsHeight: fillsHeight)
            }
        }
        .buttonStyle(PressStyle())
        .sensoryFeedback(.impact(weight: .medium), trigger: taps)
        .accessibilityLabel("Pumping")
        .accessibilityHint(mine == nil ? "Asks which side: left, right or both, and starts now. Or log an earlier pump."
                                       : "Finish your pump, or log an earlier one.")
    }

    private func start(_ side: PumpSide) {
        taps += 1
        // No Undo bar: the card has Stop · discard for as long as it runs, as a feed has.
        store.change {
            _ = $0.startPump(babyID: babyID, side: side, by: me, timeZoneID: TimeZone.current.identifier, now: Date())
        }
    }
}

/// A pump to finish, for `sheet(item:)`.
struct PumpFinish: Identifiable {
    let id: String
}

/// A running pump at the top of Home (PU3): who, the side, the time running, the side buttons,
/// Stop · discard and Finish. Both phones show it, and either can finish it.
struct PumpCard: View {
    let pump: EventSnapshot
    let facts: HomeFacts
    let me: MemberID
    let babyID: String
    let onUndo: (UndoAction) -> Void
    /// Opens Finish for the pump with this ID. The sheet belongs to the page, never to this card,
    /// which goes the moment the pump ends on the other phone or the watch (30 Dec 2026).
    let finishPump: (String) -> Void
    @State private var stopping = false
    @State private var taps = 0

    private var store: HouseholdStore { AppModel.shared.store }

    var body: some View {
        let side = pump.payload?.pump?.side ?? .both
        let pumper = facts.data.pumper(pump)
        let mine = pumper == me
        let who = mine ? nil : facts.name(pumper).capitalizedFirst
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                FeedMarkView(.pump, size: 22, relativeTo: .title3, colour: Theme.pumpMark)
                    .accessibilityHidden(true)
                Text(PumpText.title(who: who)).feedText(.tileValue)
                Spacer(minLength: 8)
                Text(timerInterval: pump.event.startedAt...Date.distantFuture, countsDown: false)
                    .feedText(.total)
                    .monospacedDigit()
                    .accessibilityLabel(PumpText.spokenSince(pump.event.startedAt))
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 8) {
                ForEach(PumpSide.allCases, id: \.self) { choice in
                    PumpSideButton(side: choice, selected: side == choice) {
                        guard side != choice else { return }
                        change(message: "\(PumpText.side(choice)) side") {
                            $0.setPumpSide(pump.id, to: choice, by: me, now: Date())
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                BigButton(title: "Stop · discard", prominent: false) { stopping = true }
                    .frame(maxWidth: 150)
                    .accessibilityLabel("Stop and discard this pump")
                BigButton(title: "Finish", prominent: false) { finishPump(pump.id) }
                    .accessibilityLabel(mine ? "Finish pumping" : "Finish pumping for \(who ?? "them")")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.pumpTint, in: RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
        .confirmationDialog("Remove this pump?", isPresented: $stopping, titleVisibility: .visible) {
            Button("Remove pump", role: .destructive) { discard() }
        } message: {
            Text("It will not be logged. To end a real pump, tap Finish.")
        }
    }

    private func discard() {
        let id = pump.id, me = me
        store.change { data in
            if !data.undoAdd(id, now: Date()) { data.delete(id, by: me, now: Date()) }
        }
    }

    /// A change to the pump, with Undo putting back only what it changed (as a feed's).
    private func change(message: String, _ body: @escaping (inout HouseholdData) -> Bool) {
        let before = store.data.events[pump.id]?.snapshot ?? pump
        store.change { _ = body(&$0) }
        let after = store.data.events[pump.id]?.snapshot ?? before
        let changed = EventSnapshot.changedFields(from: before, to: after)
        let me = me
        onUndo(UndoAction(message: message) {
            AppModel.shared.store.change { data in
                // Once the pump has ended (on either phone), Undo of a side change would put back
                // details with no amounts: it changes nothing then (review, 30 Nov 2026).
                guard data.events[before.id]?.event.endedAt == nil else { return }
                data.edit(before.id, by: me, now: Date()) { current in
                    for field in changed { current.copy(field, from: before) }
                }
            }
        })
    }
}

/// Left, Right or Both on the pump's card: the side being pumped fills with the pump colour.
struct PumpSideButton: View {
    let side: PumpSide
    let selected: Bool
    let action: () -> Void
    @Environment(\.look) private var look
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            Text(PumpText.side(side))
                .feedText(.button)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(selected && look != .night ? Theme.onPrimary : Theme.text)
                .background(selected ? Theme.pump : Theme.surface, in: RoundedRectangle(cornerRadius: Radius.smallButton))
                .contentShape(RoundedRectangle(cornerRadius: Radius.smallButton))
        }
        .buttonStyle(PressStyle())
        .sensoryFeedback(.selection, trigger: taps)
        .accessibilityLabel(PumpText.side(side))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Finish (PU2): each side's amount on a wheel (two side by side for Both), then Save; "Later"
/// finishes it with no amounts, to add them when editing.
struct PumpFinishSheet: View {
    let pumpID: String
    let me: MemberID
    let babyID: String
    var onUndo: ((UndoAction) -> Void)?
    @State private var left: Int
    @State private var right: Int
    /// A wheel this parent turned: it keeps showing, and its amount is saved, whatever another
    /// device does to the pump's side meanwhile.
    @State private var leftTurned = false
    @State private var rightTurned = false
    @Environment(\.dismiss) private var dismiss

    private var store: HouseholdStore { AppModel.shared.store }

    init(pumpID: String, me: MemberID, babyID: String, onUndo: ((UndoAction) -> Void)? = nil) {
        self.pumpID = pumpID
        self.me = me
        self.babyID = babyID
        self.onUndo = onUndo
        let data = AppModel.shared.store.data
        let pump = data.events[pumpID]?.snapshot.payload?.pump
        let last = data.lastPumpAmounts(babyID: babyID)
        // On the other parent's phone the wheels start at "Not set", so a quick Save never puts
        // guessed amounts over the pumping parent's own (review, 30 Nov 2026).
        let theirs = data.events[pumpID].map { data.pumper($0.snapshot) != me } ?? false
        // A pump that already has an amount starts there, with no guess for a side without one.
        let guess = !theirs && pump?.hasAmounts != true
        _left = State(initialValue: pump?.leftML ?? (guess ? AmountWheel.start(last.left) : 0))
        _right = State(initialValue: pump?.rightML ?? (guess ? AmountWheel.start(last.right) : 0))
    }

    var body: some View {
        let pump = store.data.events[pumpID]?.snapshot
        let details = pump?.payload?.pump
        let asked = asks(pump)
        // The amounts as Save would leave them: a side already saved elsewhere counts in the total.
        let leftML = asked.left ? left : details?.leftML ?? 0
        let rightML = asked.right ? right : details?.rightML ?? 0
        let both = (asked.left || details?.leftML != nil) && (asked.right || details?.rightML != nil)
        let side = both ? PumpSide.both : asked.left ? .left : .right
        let pumper = pump.map { store.data.pumper($0) }
        let name = pumper.flatMap { $0 == me ? nil : AppModel.shared.memberNames[$0] }
        VStack(alignment: .leading, spacing: 14) {
            Text(PumpText.finishQuestion(name: name)).feedText(.title).accessibilityAddTraits(.isHeader)
            if asked.left || asked.right {
                HStack(alignment: .top, spacing: 12) {
                    if asked.left { wheel("Left", $left, turned: $leftTurned, has: details?.leftML != nil) }
                    if asked.right { wheel("Right", $right, turned: $rightTurned, has: details?.rightML != nil) }
                }
                if pump?.event.endedAt != nil, let saved = PumpText.savedAlready(details) {
                    Text(saved).feedText(.body).foregroundStyle(Theme.textMuted).frame(maxWidth: .infinity)
                }
                if let total = PumpText.total(side: side, left: leftML, right: rightML) {
                    // Both sides together, as History will show it (Parent A, 18 Dec 2026).
                    Text(total).feedText(.tileValue)
                        .frame(maxWidth: .infinity)
                        .contentTransition(.numericText(value: Double(leftML + rightML)))
                        .animation(.default, value: leftML + rightML)
                }
                HStack(spacing: 8) {
                    BigButton(title: "Later", prominent: false) { finish(withAmounts: false) }
                        .frame(maxWidth: 150)
                        .accessibilityHint("Finishes the pump now. Add the amounts later by editing it.")
                    BigButton(title: "Save", prominent: true) { finish(withAmounts: true) }
                        .accessibilityLabel(PumpText.spokenSave(side: side, left: leftML, right: rightML))
                }
            } else {
                // Finished with its amounts, or removed, on the other phone or the watch meanwhile.
                Text(PumpText.alreadyOver(pump)).feedText(.body).foregroundStyle(Theme.textMuted)
                BigButton(title: "Close", prominent: false) { dismiss() }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(Theme.text)
        .background(Theme.background.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        // An amount another device gave shows on a wheel this parent hasn't turned.
        .onChange(of: details?.leftML) { if !leftTurned, let ml = details?.leftML { left = ml } }
        .onChange(of: details?.rightML) { if !rightTurned, let ml = details?.rightML { right = ml } }
    }

    /// The sides whose wheels show. While it runs: the side being pumped, and any wheel turned here.
    /// Once it has ended on the other phone or the watch, only those of them with no amount yet
    /// (`finishPump` never replaces one then). None for a pump removed.
    private func asks(_ pump: EventSnapshot?) -> (left: Bool, right: Bool) {
        guard let pump, pump.event.deletedAt == nil, let details = pump.payload?.pump else { return (false, false) }
        let running = pump.event.endedAt == nil
        return ((details.side != .right || leftTurned) && (running || details.leftML == nil),
                (details.side != .left || rightTurned) && (running || details.rightML == nil))
    }

    /// `has`: this side already has an amount, so the wheel has no "Not set" (the form takes an
    /// amount off).
    private func wheel(_ label: String, _ ml: Binding<Int>, turned: Binding<Bool>, has: Bool) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                FeedMarkView(.pump, size: 16, relativeTo: .subheadline, colour: Theme.pumpMark).accessibilityHidden(true)
                Text(label).feedText(.label).foregroundStyle(Theme.textMuted)
            }
            AmountWheel(ml: Binding { ml.wrappedValue } set: {
                ml.wrappedValue = $0
                turned.wrappedValue = true
            }, label: "\(label) side", allowsNotSet: !has)
                .accessibilityLabel("\(label) side")
        }
        .frame(maxWidth: .infinity)
    }

    private func finish(withAmounts: Bool) {
        let before = store.data.events[pumpID]?.snapshot
        let id = pumpID, me = me
        // Only the sides whose wheels show: another wheel still holds the last pump's amount. A wheel
        // nobody turned never replaces an amount.
        let asked = asks(before), now = before?.payload?.pump
        let leftML = withAmounts && asked.left && left > 0 && (leftTurned || now?.leftML == nil) ? left : nil
        let rightML = withAmounts && asked.right && right > 0 && (rightTurned || now?.rightML == nil) ? right : nil
        let finished = store.change { $0.finishPump(id, leftML: leftML, rightML: rightML, by: me, now: Date()) }
        dismiss()
        guard finished, let before, let after = store.data.events[id]?.snapshot else { return }
        onUndo?(UndoAction(message: PumpText.finished(after.payload?.pump)) {
            AppModel.shared.store.change { _ = $0.undoFinishPump(id, before: before, after: after, by: me, now: Date()) }
        })
    }
}

/// The words of live pumping.
enum PumpText {
    static func side(_ side: PumpSide) -> String {
        switch side {
        case .left: "Left"
        case .right: "Right"
        case .both: "Both"
        }
    }

    /// "How much did you pump?", or "How much did Sam pump?" on the other parent's phone.
    static func finishQuestion(name: String?) -> String {
        name.map { "How much did \($0) pump?" } ?? "How much did you pump?"
    }

    /// "Pumping", or "Sam is pumping" on the other phone.
    static func title(who: String?) -> String {
        who.map { "\($0) is pumping" } ?? "Pumping"
    }

    /// "Started at 10:42", for VoiceOver (the timer itself reads as a number).
    static func spokenSince(_ start: Date) -> String {
        "Started at \(start.formatted(date: .omitted, time: .shortened))"
    }

    static func spokenSave(side: PumpSide, left: Int, right: Int) -> String {
        var parts: [String] = []
        if side != .right { parts.append(left > 0 ? "left \(left) millilitres" : "left not set") }
        if side != .left { parts.append(right > 0 ? "right \(right) millilitres" : "right not set") }
        if side == .both, left + right > 0 { parts.append("\(left + right) millilitres in all") }
        return "Save: " + parts.joined(separator: ", ")
    }

    /// Under the two wheels of a pump on both sides: "Total 110 ml", what History shows once
    /// saved. None for one side, whose wheel is its total, or with no amount set (Parent A, 18 Dec
    /// 2026). A side left at "Not set" adds nothing, as in History.
    static func total(side: PumpSide, left: Int, right: Int) -> String? {
        guard side == .both, left + right > 0 else { return nil }
        return "Total \(left + right) ml"
    }

    /// The Undo card after Finish: "Pumped 110 ml", or "Pumping finished".
    static func finished(_ pump: PumpDetails?) -> String {
        guard let pump, pump.hasAmounts else { return "Pumping finished" }
        return "Pumped \(pump.totalML) ml"
    }

    /// Beside Finish's one wheel, when the other side was saved elsewhere meanwhile.
    static func savedAlready(_ pump: PumpDetails?) -> String? {
        if let ml = pump?.leftML { return "Left is saved: \(ml) ml" }
        if let ml = pump?.rightML { return "Right is saved: \(ml) ml" }
        return nil
    }

    /// In place of Finish's wheels, once there is nothing left to ask.
    static func alreadyOver(_ pump: EventSnapshot?) -> String {
        guard let pump, pump.event.deletedAt == nil else { return "This pump has been removed." }
        return "This pump has already finished: \(pump.payload?.pump?.totalML ?? 0) ml."
    }
}
