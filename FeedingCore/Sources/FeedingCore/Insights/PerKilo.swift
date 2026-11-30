import Foundation

// Feeds per kilo (Parent A, 29 Nov 2026, `docs/planning/18-feeds-per-kilo.md`, FP1 A, FP2 A, FP5,
// FP6 B, and Codex's review of the plan, 9 and 10): for each whole day, the bottles in ml per kilo
// of the last weight logged by then, with the bottles finished, beside the guide's own words for
// each milk (`FeedGuides`, in the app). Facts only: the app never says where the number sits, and
// the AI never sees any of it.

/// The weight a day's number used: the latest one logged by the end of that day.
public struct PerKiloWeight: Hashable, Sendable {
    public var id: String
    public var grams: Int
    /// The household date it was logged on.
    public var date: PlainDate

    public init(id: String, grams: Int, date: PlainDate) {
        self.id = id
        self.grams = grams
        self.date = date
    }
}

/// One whole day's bottles against the last weight.
public struct PerKiloDay: Hashable, Sendable, Identifiable {
    public var date: PlainDate
    public var id: PlainDate { date }
    /// The amounts taken, by milk.
    public var formulaML = 0
    public var expressedML = 0
    /// Every bottle the day's feeds hold, with an amount or not.
    public var bottles = 0
    public var formulaBottles = 0
    public var expressedBottles = 0
    /// Bottles logged with no amount taken: not in the totals.
    public var bottlesWithoutAmount = 0
    /// Feeds at the breast: breastfeeds aren't measured, so they aren't in the number (FP2).
    public var breastFeeds = 0
    /// Bottles with both amounts, and of those the ones with nothing left (FP5).
    public var withBothAmounts = 0
    public var finished = 0
    /// Bottles with no made-up amount: neither finished nor not.
    public var withoutMadeUp = 0
    /// Bottles with an amount taken but no made-up amount (the note under the number).
    public var takenWithoutMadeUp = 0
    /// Feeds whose details this version can't read: not in the number either.
    public var unreadableFeeds = 0
    /// The latest weight logged by the end of the day; nil before the first.
    public var weight: PerKiloWeight?
    /// Whether the guide's words for each milk apply on this day: that milk was in a bottle, and
    /// the baby's age that day is within the words' own ages (formula from day 7 to 6 months,
    /// breast milk from 1 month to 6 months). False with no birth date.
    public var formulaGuide = false
    public var breastMilkGuide = false

    public var totalML: Int { formulaML + expressedML }

    public init(date: PlainDate) {
        self.date = date
    }

    /// The total in whole ml per kg of `weight`: nil with no weight or no bottle amount logged.
    public var perKilo: Int? {
        guard let weight, weight.grams > 0, bottles > bottlesWithoutAmount else { return nil }
        return Int((Double(totalML) * 1000 / Double(weight.grams)).rounded())
    }
}

/// The `count` household dates ending yesterday, newest first, whatever day a chart above shows;
/// today is never one (part of a day is always short of a daily amount). Days before the first
/// feed logged are left out. Days run midnight to midnight in `timeZone`, the household's, and a
/// feed counts on the day it started, a feed still running from yesterday included. Pass
/// `visibleSnapshots`, so a feed logged on both phones counts once; deleted entries, other babies
/// and anything after `now` (a clock set back) are left out, as on the Graphs tab.
/// `isBreastfeed` is the app's own rule (`HouseholdData.isBreastfeed`: sides logged, or a feed done
/// by the parent who breastfeeds), so a breastfeed logged with no sides still gets FP2's note.
public func perKiloDays(_ snapshots: [EventSnapshot], babyID: String, timeZone: TimeZone, birthDate: PlainDate?,
                        now: Date, count: Int = 7,
                        isBreastfeed: (EventSnapshot) -> Bool = { $0.payload?.feed?.breast.isEmpty == false }) -> [PerKiloDay] {
    let live = graphSnapshots(snapshots, babyID: babyID, now: now).filter { $0.event.kind == .feed }
    guard let first = live.map(\.event.startedAt).min() else { return [] }
    let firstDate = PlainDate(first, in: timeZone)
    let yesterday = PlainDate(now, in: timeZone).adding(days: -1)

    var feedsByDay: [PlainDate: [EventSnapshot]] = [:]
    for snapshot in live {
        feedsByDay[PlainDate(snapshot.event.startedAt, in: timeZone), default: []].append(snapshot)
    }
    // Weights above 0, oldest first by the time they were measured, ties by ID, so the latest of
    // a day is the last (a correction later the same day wins, whatever its ID).
    let weights = snapshots
        .filter { $0.event.kind == .growth && $0.event.deletedAt == nil && $0.event.babyID == babyID && $0.event.startedAt <= now }
        .sorted { ($0.event.startedAt, $0.id) < ($1.event.startedAt, $1.id) }
        .compactMap { snapshot -> PerKiloWeight? in
            guard let grams = snapshot.payload?.growth?.weightGrams, grams > 0 else { return nil }
            return PerKiloWeight(id: snapshot.id, grams: grams, date: PlainDate(snapshot.event.startedAt, in: timeZone))
        }

    var days: [PerKiloDay] = []
    for offset in 0..<max(0, count) {
        let date = yesterday.adding(days: -offset)
        guard date >= firstDate else { break }
        var day = PerKiloDay(date: date)
        for snapshot in feedsByDay[date] ?? [] {
            if isBreastfeed(snapshot) { day.breastFeeds += 1 }
            guard let feed = snapshot.payload?.feed else {
                if snapshot.payload == nil { day.unreadableFeeds += 1 }
                continue
            }
            for bottle in feed.bottles {
                day.bottles += 1
                switch bottle.milk {
                case .formula:
                    day.formulaBottles += 1
                    day.formulaML += bottle.ml ?? 0
                case .expressed:
                    day.expressedBottles += 1
                    day.expressedML += bottle.ml ?? 0
                }
                if bottle.ml == nil { day.bottlesWithoutAmount += 1 }
                if bottle.madeUpML == nil { day.withoutMadeUp += 1 }
                if bottle.madeUpML == nil, bottle.ml != nil { day.takenWithoutMadeUp += 1 }
                if let finished = bottle.finished {
                    day.withBothAmounts += 1
                    if finished { day.finished += 1 }
                }
            }
        }
        day.weight = weights.last { $0.date <= date }
        if let birthDate {
            day.formulaGuide = day.formulaBottles > 0 && date >= birthDate.adding(days: 7) && date < birthDate.adding(months: 6)
            day.breastMilkGuide = day.expressedBottles > 0 && date >= birthDate.adding(months: 1) && date < birthDate.adding(months: 6)
        }
        days.append(day)
    }
    return days
}

extension PlainDate {
    /// The same date `months` calendar months later, or the month's last day when it is shorter:
    /// one month from 31 January is 28 (or 29) February (Codex review of `18-feeds-per-kilo.md`, 10).
    public func adding(months: Int) -> PlainDate {
        let index = year * 12 + (month - 1) + months
        let newYear = index / 12, newMonth = index % 12 + 1
        var lastDay = 31
        while PlainDate(year: newYear, month: newMonth, day: lastDay) == nil { lastDay -= 1 }
        return PlainDate(year: newYear, month: newMonth, day: min(day, lastDay))!
    }
}
