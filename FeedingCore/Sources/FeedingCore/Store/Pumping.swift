import Foundation

// Live pumping (`docs/planning/20-live-pumping.md`): a pump starts when a parent picks Left,
// Right or Both, runs with no end like a feed, and is finished with each side's amount (or none,
// "Later"). A running pump never touches the alerts: `reconcile` reads feeds only.

extension HouseholdData {
    /// The pumps of `babyID` running at `now` (`Event.isRunningPump`), oldest first.
    public func pumpsInProgress(babyID: String, now: Date) -> [EventSnapshot] {
        events.values.map(\.snapshot)
            .filter { $0.event.babyID == babyID && $0.event.isRunningPump(at: now) && $0.payload?.pump != nil }
            .sorted { ($0.event.startedAt, $0.event.id) < ($1.event.startedAt, $1.event.id) }
    }

    /// Starts a pump now on `side` (PU3). Returns its ID.
    @discardableResult
    public mutating func startPump(id: String = UUID().uuidString, babyID: String, side: PumpSide, by member: MemberID,
                                   timeZoneID: String, now: Date) -> String {
        add(id: id, kind: .pump, babyID: babyID, startedAt: now, payload: EventPayload(pump: PumpDetails(side: side)),
            by: member, timeZoneID: timeZoneID, now: now)
    }

    /// Changes a running pump's side. False for a pump already finished, deleted or unknown.
    @discardableResult
    public mutating func setPumpSide(_ id: String, to side: PumpSide, by member: MemberID, now: Date) -> Bool {
        guard let event = events[id]?.event, event.kind == .pump, event.endedAt == nil, event.deletedAt == nil else { return false }
        return edit(id, by: member, now: now) { $0.payload?.pump?.side = side }
    }

    /// Finishes a running pump now (PU2), with each side's amount, or none ("Later"). An amount
    /// for a side the pump didn't use is left out. False for a pump already finished, deleted or
    /// unknown, so a second Finish (the other phone, a tap sent twice) changes nothing.
    @discardableResult
    public mutating func finishPump(_ id: String, leftML: Int?, rightML: Int?, by member: MemberID, now: Date) -> Bool {
        guard let event = events[id]?.event, event.kind == .pump, event.endedAt == nil, event.deletedAt == nil,
              let side = events[id]?.snapshot.payload?.pump?.side else { return false }
        return edit(id, by: member, now: now) { snapshot in
            snapshot.event.endedAt = max(now, snapshot.event.startedAt)
            snapshot.payload?.pump?.leftML = side == .right ? nil : PumpAmounts.clean(leftML)
            snapshot.payload?.pump?.rightML = side == .left ? nil : PumpAmounts.clean(rightML)
        }
    }

    /// Who is pumping: the parent who breastfeeds ("Who breastfeeds?"), or a stored "done by",
    /// else whoever started it: the rule "Who did what" counts it by (`WhoDidIt`). The card names
    /// them, and their phone and watch offer its Finish (review, 30 Nov 2026).
    public func pumper(_ pump: EventSnapshot) -> MemberID {
        WhoDidIt.answer(for: pump, breastfeeder: breastfeeder).member
    }

    /// The amounts of the latest finished pump that has them, for where the wheels start.
    public func lastPumpAmounts(babyID: String) -> (left: Int?, right: Int?) {
        var latest: (event: Event, pump: PumpDetails)?
        for stored in events.values {
            let event = stored.event
            guard event.kind == .pump, event.babyID == babyID, event.deletedAt == nil, event.endedAt != nil,
                  let pump = stored.snapshot.payload?.pump, pump.leftML != nil || pump.rightML != nil else { continue }
            if let current = latest, (current.event.startedAt, current.event.id) >= (event.startedAt, event.id) { continue }
            latest = (event, pump)
        }
        return (latest?.pump.leftML, latest?.pump.rightML)
    }
}

/// The amounts a pump's wheels offer.
public enum PumpAmounts {
    /// Every 5 ml up to this (as the bottle's wheel).
    public static let largest = 300
    public static let step = 5

    /// An amount from 0 to `largest`, or nil.
    public static func clean(_ ml: Int?) -> Int? {
        guard let ml, ml >= 0 else { return nil }
        return min(ml, largest)
    }
}

/// How long a pump with no end counts as running. Before live pumping, the pump form could save a
/// pump with "Finished" off: such an old one must never show as running, and keeps being counted.
public let pumpRunsAtMost: TimeInterval = 12 * 3600

extension Event {
    /// A pump that has started and not finished, less than `pumpRunsAtMost` ago (or after `now`,
    /// with a clock set back).
    public func isRunningPump(at now: Date) -> Bool {
        kind == .pump && endedAt == nil && deletedAt == nil && now.timeIntervalSince(startedAt) < pumpRunsAtMost
    }
}
