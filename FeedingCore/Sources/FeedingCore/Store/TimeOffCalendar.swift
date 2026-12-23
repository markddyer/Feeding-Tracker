import Foundation

// What the Time off tab draws (`docs/planning/26-time-off.md`): who has had how much (TO2 B), and
// each day's little box (TO1 A). Pure functions of the entries, so both phones draw the same.

/// The time the bar covers.
public enum TimeOffRange: String, CaseIterable, Sendable {
    case month, threeMonths, all
}

/// Each parent's time off: what has happened, and what is agreed and still to come.
public struct TimeOffBalance: Hashable, Sendable {
    public var taken: [MemberID: TimeInterval] = [:]
    public var booked: [MemberID: TimeInterval] = [:]

    public init(taken: [MemberID: TimeInterval] = [:], booked: [MemberID: TimeInterval] = [:]) {
        self.taken = taken
        self.booked = booked
    }

    /// Where the two colours meet on the bar, from 0 to 1; nil when nobody has had any.
    public func share(of left: MemberID, against right: MemberID) -> Double? {
        let mine = taken[left] ?? 0
        let total = mine + (taken[right] ?? 0)
        return total > 0 ? mine / total : nil
    }

    /// How far apart the two are, with no word on who.
    public func difference(_ one: MemberID, _ other: MemberID) -> TimeInterval {
        abs((taken[one] ?? 0) - (taken[other] ?? 0))
    }
}

/// Adds up the agreed entries in `range`. Overlapping entries of one parent count once; an entry
/// over the edge of the range counts for its part inside it; one going on now is split at now.
public func timeOffBalance(_ entries: [TimeOffEntry], range: TimeOffRange, now: Date, timeZone: TimeZone) -> TimeOffBalance {
    let month = PlainDate(now, in: timeZone).monthStart
    let from: Date
    let to: Date
    switch range {
    case .month: (from, to) = (month.firstMoment(in: timeZone), month.addingMonths(1).firstMoment(in: timeZone))
    case .threeMonths: (from, to) = (month.addingMonths(-2).firstMoment(in: timeZone), month.addingMonths(1).firstMoment(in: timeZone))
    case .all: (from, to) = (.distantPast, .distantFuture)
    }
    var balance = TimeOffBalance()
    for (member, theirs) in Dictionary(grouping: entries.filter { $0.status == .agreed }, by: \.member) {
        let spans = theirs.map { (max($0.timeOff.start, from), min($0.timeOff.end, to)) }
        balance.taken[member] = covered(spans.map { ($0.0, min($0.1, now)) })
        balance.booked[member] = covered(spans.map { (max($0.0, now), $0.1) })
    }
    return balance
}

/// The time the spans cover together, each moment once.
private func covered(_ spans: [(Date, Date)]) -> TimeInterval {
    var total: TimeInterval = 0
    var reached = Date.distantPast
    for (start, end) in spans.filter({ $0.1 > $0.0 }).sorted(by: { $0.0 < $1.0 }) where end > reached {
        total += end.timeIntervalSince(max(start, reached))
        reached = end
    }
    return total
}

/// One entry's part of a day's box: 0 is the box's top (07:00), 1 its bottom (21:00).
public struct TimeOffBlock: Hashable, Sendable, Identifiable {
    public enum Style: Hashable, Sendable {
        /// It has started: solid.
        case taken
        /// Agreed and still to come: an outline.
        case booked
        /// Waiting for a yes, or passed with no answer: a broken outline.
        case waiting
    }

    public var id: String
    public var member: MemberID
    public var style: Style
    public var top: Double
    public var bottom: Double
}

/// One day of the calendar.
public struct TimeOffDay: Hashable, Sendable {
    public var date: PlainDate
    /// What the day's list shows, earliest first. A "Not then" is not on the calendar.
    public var entries: [TimeOffEntry]
    public var blocks: [TimeOffBlock]
    /// Both parents are off at the same time: each keeps to their own half of the box.
    public var sideBySide: Bool
}

/// The day's entries and its box. An entry belongs to the day it starts on, and to a later day only
/// if it reaches into that day's hours: an evening out until 01:00 is not on the next day.
/// `minimum` is the least height a block is drawn at, as a part of the box, so an hour can be seen.
public func timeOffDay(_ date: PlainDate, _ entries: [TimeOffEntry], now: Date, timeZone: TimeZone, minimum: Double) -> TimeOffDay {
    let opens = date.moment(at: TimeOffPart.dayStart, in: timeZone)
    let closes = date.moment(at: TimeOffPart.dayEnd, in: timeZone)
    let shown = entries.filter { entry in
        entry.status != .declined && (PlainDate(entry.timeOff.start, in: timeZone) == date
            || (entry.timeOff.start < closes && entry.timeOff.end > opens))
    }
    let first = Double(TimeOffPart.dayStart.minutesSinceMidnight)
    let length = Double(TimeOffPart.dayEnd.minutesSinceMidnight) - first
    /// Read off the clock, so a full day fills the box on the day the clocks change too.
    func place(_ moment: Date) -> Double {
        let reading = WallClock.reading(moment, in: timeZone)
        if reading.date < date { return 0 }
        if reading.date > date { return 1 }
        return min(1, max(0, (Double(reading.time.minutesSinceMidnight) - first) / length))
    }
    let blocks = shown.map { entry in
        var top = place(entry.timeOff.start)
        var bottom = place(entry.timeOff.end)
        if bottom - top < minimum {
            top = min(top, 1 - minimum)
            bottom = top + minimum
        }
        let style: TimeOffBlock.Style = entry.status == .waiting ? .waiting : entry.timeOff.start <= now ? .taken : .booked
        return TimeOffBlock(id: entry.id, member: entry.member, style: style, top: top, bottom: bottom)
    }
    let sideBySide = blocks.contains { one in
        blocks.contains { $0.member != one.member && $0.top < one.bottom - 0.001 && $0.bottom > one.top + 0.001 }
    }
    return TimeOffDay(date: date, entries: shown, blocks: blocks, sideBySide: sideBySide)
}

/// A month as the calendar draws it: weeks from Monday, with nil before the 1st.
public func timeOffMonth(_ month: PlainDate) -> [PlainDate?] {
    let first = month.monthStart
    let days = first.addingMonths(1).days(since: first)
    // Julian day 0 was a Monday.
    return Array(repeating: nil, count: first.julianDay % 7) + (0..<days).map { first.adding(days: $0) }
}

/// The entry that already covers part of a draft's time, for each parent: the one who will be off
/// (it counts once), and the other one (both off at once). Never the entry being changed.
public func timeOffClashes(_ draft: TimeOffDraft, with entries: [TimeOffEntry], except id: String?) -> (same: TimeOffEntry?, other: TimeOffEntry?) {
    let clashing = entries.filter {
        $0.id != id && $0.status != .declined && $0.timeOff.start < draft.end && $0.timeOff.end > draft.start
    }
    return (clashing.first { $0.member == draft.member }, clashing.first { $0.member != draft.member })
}
