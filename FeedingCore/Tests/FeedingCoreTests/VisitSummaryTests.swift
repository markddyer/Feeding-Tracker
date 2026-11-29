import Foundation
import Testing
@testable import FeedingCore

/// "For the health visitor" (`docs/planning/16-health-visitor-summary.md`): the log over whole days,
/// as averages, lowest and highest days, and day by day. Counted as the Graphs tab counts.
@Suite("For the health visitor")
struct VisitSummaryTests {
    func feed(_ start: Date, bottles: [Bottle] = [], breast: [BreastSegment] = [], babyID: String = baby,
              deletedAt: Date? = nil) -> EventSnapshot {
        snapshot(start, babyID: babyID, deletedAt: deletedAt, payload: EventPayload(feed: FeedDetails(breast: breast, bottles: bottles)))
    }

    func formula(_ start: Date, _ ml: Int) -> EventSnapshot { feed(start, bottles: [Bottle(milk: .formula, ml: ml)]) }

    func poo(_ at: Date, _ colour: PooColour?, wee: Bool = false) -> EventSnapshot {
        snapshot(at, kind: .nappy, payload: EventPayload(nappy: NappyDetails(wee: wee, poo: true, colour: colour)))
    }

    func weight(_ at: Date, _ grams: Int?, lengthMM: Int? = nil, id: String = UUID().uuidString) -> EventSnapshot {
        snapshot(at, id: id, kind: .growth, payload: EventPayload(growth: GrowthDetails(weightGrams: grams, lengthMM: lengthMM)))
    }

    func medicine(_ at: Date, _ name: String, amount: String? = nil, deletedAt: Date? = nil) -> EventSnapshot {
        snapshot(at, kind: .medicine, deletedAt: deletedAt, payload: EventPayload(medicine: MedicineDetails(name: name, amount: amount)))
    }

    func summary(_ events: [EventSnapshot], from: String, to: String, zone: TimeZone = london, now: Date) -> VisitSummary? {
        visitSummary(events, babyID: baby, timeZone: zone, dayHours: .standard, from: date(from), to: date(to), now: now)
    }

    // MARK: The span

    /// Whole days only: the span ends yesterday, as today isn't over.
    @Test func theSpanEndsYesterday() throws {
        let events = (20...28).map { formula(at(2026, 11, $0, 9), 100) }
        let shown = try #require(summary(events, from: "2026-11-21", to: "2026-11-28", now: at(2026, 11, 28, 15, 20)))
        #expect(shown.from == date("2026-11-21"))
        #expect(shown.to == date("2026-11-27"))
        #expect(shown.dayCount == 7)
        #expect(shown.days.map(\.feeds) == Array(repeating: 1, count: 7), "today's feed isn't counted")
    }

    @Test func theSpanStartsNoEarlierThanTheFirstDayLogged() throws {
        let events = [weight(at(2026, 11, 24, 10), 3600), formula(at(2026, 11, 25, 9), 100)]
        let shown = try #require(summary(events, from: "2026-11-01", to: "2026-11-27", now: at(2026, 11, 28, 8)))
        #expect(shown.from == date("2026-11-24"), "a weight counts as something logged")
        #expect(shown.dayCount == 4)
    }

    @Test func nothingBeforeTodayGivesNoSummary() {
        let events = [formula(at(2026, 11, 28, 9), 100)]
        #expect(summary(events, from: "2026-11-21", to: "2026-11-27", now: at(2026, 11, 28, 15)) == nil)
        #expect(summary([], from: "2026-11-21", to: "2026-11-27", now: at(2026, 11, 28, 15)) == nil)
        #expect(summary([formula(at(2026, 11, 20, 9), 100)], from: "2026-11-27", to: "2026-11-21", now: at(2026, 11, 28, 15)) == nil,
                "from after to")
    }

    /// Days run from midnight, not from the 21:00 start of the night rota.
    @Test func daysRunMidnightToMidnight() throws {
        let events = [formula(at(2026, 11, 25, 21, 30), 100), formula(at(2026, 11, 25, 23, 59), 90), formula(at(2026, 11, 26, 0, 0), 80)]
        let shown = try #require(summary(events, from: "2026-11-25", to: "2026-11-26", now: at(2026, 11, 28, 9)))
        #expect(shown.days.map(\.bottleML) == [190, 80])
    }

    /// A clock set back: entries "after now" are left out, so are the days they started.
    @Test func entriesAfterNowAreLeftOut() throws {
        let events = [formula(at(2026, 11, 24, 9), 100), formula(at(2026, 11, 27, 9), 100)]
        let shown = try #require(summary(events, from: "2026-11-20", to: "2026-11-27", now: at(2026, 11, 26, 10)))
        #expect(shown.to == date("2026-11-25"))
        #expect(shown.days.map(\.feeds) == [1, 0])
        #expect(visitFirstDay(events, babyID: baby, timeZone: london, now: at(2026, 11, 23, 10)) == nil)
    }

    @Test func deletedEntriesAndOtherBabiesAreLeftOut() throws {
        let events = [formula(at(2026, 11, 25, 9), 100),
                      feed(at(2026, 11, 25, 10), bottles: [Bottle(milk: .formula, ml: 50)], deletedAt: at(2026, 11, 25, 11)),
                      feed(at(2026, 11, 25, 12), bottles: [Bottle(milk: .formula, ml: 70)], babyID: "baby-2"),
                      medicine(at(2026, 11, 25, 9), "Vitamin D", deletedAt: at(2026, 11, 25, 10))]
        let shown = try #require(summary(events, from: "2026-11-25", to: "2026-11-25", now: at(2026, 11, 28, 9)))
        #expect(shown.days.map(\.feeds) == [1])
        #expect(shown.days.map(\.bottleML) == [100])
        #expect(shown.medicines.isEmpty)
    }

    /// The days are the household's: a feed at 23:45 in Kolkata (UTC+5:30) is that day there, though
    /// it is 18:15 in London.
    @Test func aHalfHourTimeZoneCountsByItsOwnClock() throws {
        let kolkata = try #require(TimeZone(identifier: "Asia/Kolkata"))
        let late = at(2026, 11, 25, 23, 45, in: kolkata)
        let events = [formula(late, 100), formula(at(2026, 11, 26, 0, 15, in: kolkata), 90)]
        let shown = try #require(summary(events, from: "2026-11-25", to: "2026-11-26", zone: kolkata, now: at(2026, 11, 28, 9, in: kolkata)))
        #expect(shown.days.map(\.bottleML) == [100, 90])
    }

    /// Travel: the household's time zone decides the day, wherever the phone was.
    @Test func travelCountsOnTheHouseholdsDay() throws {
        let newYork = try #require(TimeZone(identifier: "America/New_York"))
        // 22:00 in New York on the 25th is 03:00 on the 26th in London.
        let events = [formula(at(2026, 11, 25, 22, in: newYork), 100)]
        let shown = try #require(summary(events, from: "2026-11-25", to: "2026-11-27", now: at(2026, 11, 28, 9)))
        #expect(shown.from == date("2026-11-26"))
        #expect(shown.days.first?.bottleML == 100)
    }

    // MARK: Feeds

    @Test func feedsBottlesAndBreastfeedsAddUpEachDay() throws {
        let events = [
            formula(at(2026, 11, 25, 2), 90),
            feed(at(2026, 11, 25, 6), breast: [BreastSegment(side: .left, durationSeconds: 600), BreastSegment(side: .right, durationSeconds: 300)]),
            feed(at(2026, 11, 26, 2), bottles: [Bottle(milk: .expressed, ml: 100)]),
            feed(at(2026, 11, 26, 6), bottles: [Bottle(milk: .formula, ml: 40)], breast: [BreastSegment(side: .left, durationSeconds: 480)]),
            formula(at(2026, 11, 26, 10), 120),
        ]
        let shown = try #require(summary(events, from: "2026-11-25", to: "2026-11-26", now: at(2026, 11, 28, 9)))
        #expect(shown.days.map(\.feeds) == [2, 3])
        #expect(shown.days.map(\.breastFeeds) == [1, 1])
        #expect(shown.days.map(\.breastSeconds) == [900, 480])
        #expect(shown.days.map(\.formulaML) == [90, 160])
        #expect(shown.days.map(\.expressedML) == [0, 100])
        #expect(shown.hasBreast && shown.hasBottles && shown.hasBothMilks)
        let feeds = try #require(shown.stat { Double($0.feeds) })
        #expect(feeds == VisitStat(average: 2.5, lowest: 2, highest: 3))
    }

    /// Every day counts in the averages, a day with nothing logged as 0.
    @Test func aDayWithNothingLoggedCountsAsNought() throws {
        let events = [formula(at(2026, 11, 24, 9), 100), formula(at(2026, 11, 26, 9), 200)]
        let shown = try #require(summary(events, from: "2026-11-24", to: "2026-11-26", now: at(2026, 11, 28, 9)))
        let bottles = try #require(shown.stat { Double($0.bottleML) })
        #expect(bottles == VisitStat(average: 100, lowest: 0, highest: 200))
        #expect(!shown.hasBothMilks)
        #expect(!shown.hasBreast)
        #expect(!shown.hasSleep)
    }

    /// A gap belongs to the day the later feed started, as on the graphs; the first day's first gap
    /// starts at the feed before the span. Days with no gap are left out of its average.
    @Test func theLongestGapsAreEachDaysLongest() throws {
        let events = [formula(at(2026, 11, 24, 22), 90), formula(at(2026, 11, 25, 2), 90), formula(at(2026, 11, 25, 5), 90),
                      formula(at(2026, 11, 27, 8), 90)]
        let shown = try #require(summary(events, from: "2026-11-25", to: "2026-11-27", now: at(2026, 11, 28, 9)))
        #expect(shown.days.map(\.longestGap) == [.hours(4), nil, .hours(51)])
        let gaps = try #require(shown.longestGaps)
        #expect(gaps.average == .hours(27.5))
    }

    @Test func pumpingIsCountedApart() throws {
        let events = [formula(at(2026, 11, 25, 9), 100),
                      snapshot(at(2026, 11, 25, 10), kind: .pump, payload: EventPayload(pump: PumpDetails(side: .both, leftML: 60, rightML: 50)))]
        let shown = try #require(summary(events, from: "2026-11-25", to: "2026-11-25", now: at(2026, 11, 28, 9)))
        #expect(shown.days.map(\.pumpedML) == [110])
        #expect(shown.days.map(\.pumpSessions) == [1])
        #expect(shown.days.map(\.feeds) == [1], "pumping isn't a feed")
        #expect(shown.hasPumping)
    }

    // MARK: Nappies and sleep

    @Test func nappiesAndPooColoursAreCounted() throws {
        let events = [
            nappyEvent(at(2026, 11, 25, 8)), poo(at(2026, 11, 25, 9), .green, wee: true), poo(at(2026, 11, 25, 12), .yellow),
            poo(at(2026, 11, 26, 9), .yellow), poo(at(2026, 11, 26, 10), nil), poo(at(2026, 11, 26, 11), "purple"),
            poo(at(2026, 11, 26, 12), .pale), poo(at(2026, 11, 28, 9), .brown),
        ]
        let shown = try #require(summary(events, from: "2026-11-25", to: "2026-11-26", now: at(2026, 11, 28, 10)))
        #expect(shown.days.map(\.wet) == [2, 0], "a nappy with both counts in each")
        #expect(shown.days.map(\.dirty) == [2, 4])
        #expect(shown.pooColours.map(\.colour) == [.yellow, .green, .pale, "purple"], "the panel's order, today's brown left out")
        #expect(shown.pooColours.map(\.count) == [2, 1, 1, 1])
        #expect(shown.hasNappies)
    }

    /// The night the clocks go back (25 Oct 2026): 22:00 to 06:00 is 9 hours, 7 of them on the 25th.
    @Test func sleepOverTheClocksGoingBack() throws {
        let events = [sleepEvent(at(2026, 10, 24, 22), at(2026, 10, 25, 6), id: "s1")]
        let shown = try #require(summary(events, from: "2026-10-24", to: "2026-10-25", now: at(2026, 10, 28, 9)))
        #expect(shown.days.map(\.sleepSeconds) == [.hours(2), .hours(7)])
        #expect(shown.longestSleep == VisitLongestSleep(seconds: .hours(9), day: date("2026-10-24")))
    }

    /// The night the clocks go forward (29 Mar 2026): 22:00 to 06:00 is 7 hours, 5 of them on the 29th.
    @Test func sleepOverTheClocksGoingForward() throws {
        let events = [sleepEvent(at(2026, 3, 28, 22), at(2026, 3, 29, 6))]
        let shown = try #require(summary(events, from: "2026-03-28", to: "2026-03-29", now: at(2026, 4, 1, 9)))
        #expect(shown.days.map(\.sleepSeconds) == [.hours(2), .hours(5)])
        #expect(shown.longestSleep?.seconds == .hours(7))
    }

    /// Sleeps logged on both phones are joined; a sleep still running, or one that started before the
    /// span, isn't the longest sleep.
    @Test func theLongestSleepIsAJoinedFinishedStretchThatStartedInTheSpan() throws {
        let events = [
            sleepEvent(at(2026, 11, 23, 20), at(2026, 11, 24, 8)),
            sleepEvent(at(2026, 11, 25, 1), at(2026, 11, 25, 3)), sleepEvent(at(2026, 11, 25, 2, 30), at(2026, 11, 25, 4, 30)),
            sleepEvent(at(2026, 11, 26, 13), at(2026, 11, 26, 15)),
            sleepEvent(at(2026, 11, 27, 22)),
        ]
        let shown = try #require(summary(events, from: "2026-11-24", to: "2026-11-27", now: at(2026, 11, 28, 9)))
        #expect(shown.longestSleep == VisitLongestSleep(seconds: .hours(3.5), day: date("2026-11-25")))
        #expect(shown.days.first?.sleepSeconds == .hours(8), "the sleep from the 23rd still counts on the 24th")
    }

    /// A clock set back to 02:00: a sleep logged 22:00 to 04:00 is cut at now, so it isn't a
    /// finished sleep yet and can't be the longest (Codex review, 5).
    @Test func aSleepEndingAfterNowIsNotTheLongest() throws {
        let events = [sleepEvent(at(2026, 11, 25, 13), at(2026, 11, 25, 14)),
                      sleepEvent(at(2026, 11, 26, 22), at(2026, 11, 27, 4))]
        let shown = try #require(summary(events, from: "2026-11-25", to: "2026-11-26", now: at(2026, 11, 27, 2)))
        #expect(shown.longestSleep == VisitLongestSleep(seconds: .hours(1), day: date("2026-11-25")))
        #expect(shown.days.last?.sleepSeconds == .hours(2), "its part before midnight still counts")
    }

    // MARK: Weight and medicines

    @Test func theWeightChangeIsTheNewestInTheSpanMinusTheOldest() throws {
        let events = [weight(at(2026, 11, 12, 10), 3620), weight(at(2026, 11, 19, 10), 3800), weight(at(2026, 11, 22, 10), nil, lengthMM: 540),
                      weight(at(2026, 11, 26, 10), 3980)]
        let both = try #require(summary(events, from: "2026-11-15", to: "2026-11-27", now: at(2026, 11, 28, 9)))
        #expect(both.growth.count == 3, "a length alone is a growth entry too")
        #expect(both.weightChange == VisitWeightChange(grams: 180, since: at(2026, 11, 19, 10)))
        #expect(both.lastWeightBefore == nil)

        let one = try #require(summary(events, from: "2026-11-21", to: "2026-11-27", now: at(2026, 11, 28, 9)))
        #expect(one.weightChange == VisitWeightChange(grams: 180, since: at(2026, 11, 19, 10)), "one weight: since the one before")

        let none = try #require(summary(events + [formula(at(2026, 11, 13, 9), 90)], from: "2026-11-13", to: "2026-11-18",
                                        now: at(2026, 11, 28, 9)))
        #expect(none.weightChange == nil)
        #expect(none.lastWeightBefore?.grams == 3620)
    }

    /// By name, how many times and on how many days. Never the amount.
    @Test func medicinesAreCountedByName() throws {
        let events = [medicine(at(2026, 11, 25, 9), "Vitamin D", amount: "1 drop"), medicine(at(2026, 11, 25, 21), "vitamin d "),
                      medicine(at(2026, 11, 26, 9), "Vitamin D"), medicine(at(2026, 11, 26, 10), "Gripe water"),
                      medicine(at(2026, 11, 26, 11), "  "), medicine(at(2026, 11, 28, 9), "Vitamin D")]
        let shown = try #require(summary(events, from: "2026-11-25", to: "2026-11-27", now: at(2026, 11, 28, 10)))
        #expect(shown.medicines == [VisitMedicine(name: "Vitamin D", times: 3, days: 2), VisitMedicine(name: "Gripe water", times: 1, days: 1)])
    }
}
