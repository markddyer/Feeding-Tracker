import Foundation

// "For the health visitor" (Parent A, 28 Nov 2026, `docs/planning/16-health-visitor-summary.md`):
// the log over whole days, as averages, lowest and highest days, and day by day, to show at a
// visit or share as a page of paper. Facts only: counts, amounts and lengths. Never a target, a
// "normal" or a verdict. It counts as the Graphs tab does (`graphDays`, `rhythmDays`), so the
// summary and the graphs always agree.

/// One whole day of the summary, midnight to midnight in the household's time zone.
public struct VisitDay: Hashable, Sendable, Identifiable {
    public var date: PlainDate
    public var feeds = 0
    /// Feeds with the breast, and the time on both sides.
    public var breastFeeds = 0
    public var breastSeconds = 0
    public var formulaML = 0
    public var expressedML = 0
    public var pumpSessions = 0
    public var pumpedML = 0
    /// The longest time from one feed's start to the next, among the gaps that ended this day.
    public var longestGap: TimeInterval?
    /// Nappies with a wee, and with a poo. A nappy with both counts once in each.
    public var wet = 0
    public var dirty = 0
    /// Time asleep this day, cut at midnight. Sleeps logged on both phones at once count once.
    public var sleepSeconds: TimeInterval = 0

    public init(date: PlainDate) {
        self.date = date
    }

    public var id: PlainDate { date }
    public var bottleML: Int { formulaML + expressedML }
}

/// A day on average over the span, and the lowest and highest day.
public struct VisitStat: Hashable, Sendable {
    public var average: Double
    public var lowest: Double
    public var highest: Double
}

/// How many poos of one colour were logged in the span.
public struct PooColourCount: Hashable, Sendable, Identifiable {
    public var colour: PooColour
    public var count: Int
    public var id: String { colour.rawValue }

    public init(colour: PooColour, count: Int) {
        self.colour = colour
        self.count = count
    }
}

/// The longest stretch of sleep that started in the span.
public struct VisitLongestSleep: Hashable, Sendable {
    public var seconds: TimeInterval
    /// The day it started.
    public var day: PlainDate
}

/// One growth entry in the span.
public struct VisitGrowth: Hashable, Sendable, Identifiable {
    public var id: String
    public var at: Date
    public var growth: GrowthDetails
}

/// The change in weight the summary shows: the newest weight in the span minus the oldest in it, or,
/// with one weight in the span, minus the weight before it.
public struct VisitWeightChange: Hashable, Sendable {
    public var grams: Int
    public var since: Date
}

/// One medicine logged in the span: how many times, and on how many days. Never an amount or a dose.
public struct VisitMedicine: Hashable, Sendable, Identifiable {
    public var name: String
    public var times: Int
    public var days: Int
    public var id: String { name }
}

/// The summary for the health visitor over whole days, `from` to `to`.
public struct VisitSummary: Hashable, Sendable {
    public var from: PlainDate
    public var to: PlainDate
    /// Every day of the span, oldest first, a day with nothing logged included.
    public var days: [VisitDay]
    /// The poo colours logged, in the poo panel's order; a poo with no colour isn't counted.
    public var pooColours: [PooColourCount] = []
    public var longestSleep: VisitLongestSleep?
    /// The growth entries in the span, oldest first.
    public var growth: [VisitGrowth] = []
    public var weightChange: VisitWeightChange?
    /// With no weight in the span: the last weight before it.
    public var lastWeightBefore: WeightEntry?
    /// Most times first, then by name.
    public var medicines: [VisitMedicine] = []

    public init(from: PlainDate, to: PlainDate, days: [VisitDay]) {
        self.from = from
        self.to = to
        self.days = days
    }

    public var dayCount: Int { days.count }
    public var hasBreast: Bool { days.contains { $0.breastFeeds > 0 } }
    public var hasBottles: Bool { days.contains { $0.bottleML > 0 } }
    /// Both kinds of bottle were given in the span, so the split is worth a line.
    public var hasBothMilks: Bool { days.contains { $0.formulaML > 0 } && days.contains { $0.expressedML > 0 } }
    public var hasPumping: Bool { days.contains { $0.pumpSessions > 0 } }
    public var hasGaps: Bool { days.contains { $0.longestGap != nil } }
    public var hasNappies: Bool { days.contains { $0.wet + $0.dirty > 0 } || !pooColours.isEmpty }
    /// Each nappy column of the table shows only with something in it (Codex review, 13).
    public var hasWet: Bool { days.contains { $0.wet > 0 } }
    public var hasDirty: Bool { days.contains { $0.dirty > 0 } }
    public var hasSleep: Bool { days.contains { $0.sleepSeconds > 0 } }
    public var hasFeeds: Bool { days.contains { $0.feeds > 0 } }

    /// Every day counts, a day with nothing logged as 0, as on the Graphs tab.
    public func stat(_ value: (VisitDay) -> Double) -> VisitStat? {
        let values = days.map(value)
        guard let lowest = values.min(), let highest = values.max() else { return nil }
        return VisitStat(average: values.reduce(0, +) / Double(values.count), lowest: lowest, highest: highest)
    }

    /// The days' longest gaps: only days that had one count, as a gap of 0 means nothing.
    public var longestGaps: VisitStat? {
        let values = days.compactMap(\.longestGap)
        guard let lowest = values.min(), let highest = values.max() else { return nil }
        return VisitStat(average: values.reduce(0, +) / Double(values.count), lowest: lowest, highest: highest)
    }
}

/// The first day anything the summary counts was logged for `babyID`, or nil.
public func visitFirstDay(_ snapshots: [EventSnapshot], babyID: String, timeZone: TimeZone, now: Date) -> PlainDate? {
    visitSnapshots(snapshots, babyID: babyID, now: now).map(\.event.startedAt).min().map { PlainDate($0, in: timeZone) }
}

/// The summary for whole days `from` to `to` in `timeZone`. The span ends yesterday at the latest,
/// as today isn't over, and starts no earlier than the first day logged. Nil when no whole day is
/// left: nothing logged before today, or `from` after `to`. Pass `visibleSnapshots`, so a feed
/// logged on both phones counts once.
public func visitSummary(_ snapshots: [EventSnapshot], babyID: String, timeZone: TimeZone, dayHours: DayHours,
                         from: PlainDate, to: PlainDate, now: Date) -> VisitSummary? {
    let today = PlainDate(now, in: timeZone)
    guard let first = visitFirstDay(snapshots, babyID: babyID, timeZone: timeZone, now: now) else { return nil }
    let start = max(from, first)
    let end = min(to, today.adding(days: -1))
    guard start <= end else { return nil }
    let count = end.days(since: start) + 1
    var days = (0..<count).map { VisitDay(date: start.adding(days: $0)) }
    func index(_ day: PlainDate) -> Int? {
        let offset = day.days(since: start)
        return days.indices.contains(offset) ? offset : nil
    }

    // Feeds and pumping, counted as `graphDays` does.
    let feedsAndPumps = graphSnapshots(snapshots, babyID: babyID, now: now)
    for snapshot in feedsAndPumps {
        guard let i = index(PlainDate(snapshot.event.startedAt, in: timeZone)) else { continue }
        if snapshot.event.kind == .feed {
            days[i].feeds += 1
            guard let feed = snapshot.payload?.feed else { continue }
            days[i].formulaML += feed.ml(of: .formula)
            days[i].expressedML += feed.ml(of: .expressed)
            if !feed.breast.isEmpty {
                days[i].breastFeeds += 1
                days[i].breastSeconds += feed.breast.reduce(0) { $0 + max(0, $1.durationSeconds ?? 0) }
            }
        } else {
            days[i].pumpSessions += 1
            days[i].pumpedML += snapshot.payload?.pump?.totalML ?? 0
        }
    }
    for gap in feedGaps(of: feedsAndPumps.filter { $0.event.kind == .feed }) {
        guard let i = index(PlainDate(gap.to, in: timeZone)) else { continue }
        days[i].longestGap = max(days[i].longestGap ?? 0, gap.seconds)
    }

    // Sleep and nappies, counted as the daily rhythm report does.
    for rhythm in rhythmDays(snapshots, babyID: babyID, timeZone: timeZone, dayHours: dayHours, range: .all, now: now) {
        guard let i = index(rhythm.date) else { continue }
        days[i].sleepSeconds = rhythm.sleepSeconds
        days[i].wet = rhythm.wees
        days[i].dirty = rhythm.poos
    }

    var summary = VisitSummary(from: start, to: end, days: days)
    let spanStart = start.firstMoment(in: timeZone)
    let spanEnd = end.adding(days: 1).firstMoment(in: timeZone)
    func inSpan(_ date: Date) -> Bool { date >= spanStart && date < spanEnd && date <= now }

    // Poo colours, in the poo panel's order, then any from a newer app version by name.
    var colours: [PooColour: Int] = [:]
    for nappy in nappyChanges(snapshots, babyID: babyID, from: spanStart, to: min(spanEnd, now)) where inSpan(nappy.at) {
        guard let details = nappy.details, details.poo, let colour = details.colour else { continue }
        colours[colour, default: 0] += 1
    }
    let order = PooColour.known + colours.keys.filter { !PooColour.known.contains($0) }.sorted { $0.rawValue < $1.rawValue }
    summary.pooColours = order.compactMap { colour in colours[colour].map { PooColourCount(colour: colour, count: $0) } }

    // The longest stretch of sleep that started in the span. One still running isn't counted, nor
    // one whose end is after now (a clock set back), as it is cut at now (Codex review, 5).
    let events = snapshots.map(\.event)
    let endsLater = Set(liveSleeps(events, babyID: babyID, now: now).filter { ($0.endedAt ?? .distantPast) > now }.map(\.id))
    var stretches: [(start: Date, end: Date, running: Bool)] = []
    for span in sleepSpans(events, babyID: babyID, now: now).sorted(by: { $0.start < $1.start }) {
        let running = span.running || endsLater.contains(span.id)
        if let last = stretches.last, span.start <= last.end {
            stretches[stretches.count - 1].end = max(last.end, span.end)
            stretches[stretches.count - 1].running = last.running || running
        } else {
            stretches.append((span.start, span.end, running))
        }
    }
    summary.longestSleep = stretches
        .filter { !$0.running && inSpan($0.start) && $0.end > $0.start }
        .max { ($0.end.timeIntervalSince($0.start), $1.start) < ($1.end.timeIntervalSince($1.start), $0.start) }
        .map { VisitLongestSleep(seconds: $0.end.timeIntervalSince($0.start), day: PlainDate($0.start, in: timeZone)) }

    // Growth in the span, and the weight change.
    summary.growth = snapshots.compactMap { snapshot -> VisitGrowth? in
        let event = snapshot.event
        guard event.kind == .growth, event.deletedAt == nil, event.babyID == babyID, inSpan(event.startedAt),
              let growth = snapshot.payload?.growth, !growth.isEmpty else { return nil }
        return VisitGrowth(id: event.id, at: event.startedAt, growth: growth)
    }
    .sorted { ($0.at, $0.id) < ($1.at, $1.id) }
    let allWeights = weights(snapshots, babyID: babyID).filter { $0.at <= now }
    let spanWeights = allWeights.filter { inSpan($0.at) }
    if let newest = spanWeights.last {
        if let oldest = spanWeights.first, oldest.id != newest.id {
            summary.weightChange = VisitWeightChange(grams: newest.grams - oldest.grams, since: oldest.at)
        } else if let change = newest.change, let since = newest.previousAt {
            summary.weightChange = VisitWeightChange(grams: change, since: since)
        }
    } else {
        summary.lastWeightBefore = allWeights.last { $0.at < spanStart }
    }

    // Medicines by name: how many times, on how many days. Never the amount.
    var medicines: [String: (name: String, times: Int, days: Set<PlainDate>)] = [:]
    for snapshot in snapshots {
        let event = snapshot.event
        guard event.kind == .medicine, event.deletedAt == nil, event.babyID == babyID, inSpan(event.startedAt),
              let name = snapshot.payload?.medicine?.name.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else { continue }
        let key = name.lowercased()
        var entry = medicines[key] ?? (name: name, times: 0, days: [])
        entry.times += 1
        entry.days.insert(PlainDate(event.startedAt, in: timeZone))
        medicines[key] = entry
    }
    summary.medicines = medicines.values
        .map { VisitMedicine(name: $0.name, times: $0.times, days: $0.days.count) }
        .sorted { ($1.times, $0.name.lowercased()) < ($0.times, $1.name.lowercased()) }
    return summary
}

/// The entries the summary counts: live, this baby's, started by `now`.
func visitSnapshots(_ snapshots: [EventSnapshot], babyID: String, now: Date) -> [EventSnapshot] {
    let kinds: [EventKind] = [.feed, .pump, .sleep, .nappy, .growth, .medicine]
    return snapshots.filter {
        $0.event.deletedAt == nil && $0.event.babyID == babyID && $0.event.startedAt <= now && kinds.contains($0.event.kind)
    }
}
