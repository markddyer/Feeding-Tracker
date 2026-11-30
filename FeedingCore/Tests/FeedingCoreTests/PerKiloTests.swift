import Foundation
import Testing
@testable import FeedingCore

/// Feeds per kilo (`docs/planning/18-feeds-per-kilo.md`, FP1 A, FP2 A, FP5, FP6 B; Codex's review of
/// the plan, 9 and 10): the 7 whole days ending yesterday, each day's bottles against the last
/// weight by then, the finished bottles, and when each milk's guide words apply.
@Suite("Feeds per kilo")
struct PerKiloTests {
    let now = at(2026, 11, 29, 15, 20)

    func feed(_ start: Date, _ bottles: [Bottle], breast: Bool = false, id: String = UUID().uuidString,
              end: Date? = nil, deletedAt: Date? = nil) -> EventSnapshot {
        EventSnapshot(event: Event(id: id, babyID: baby, kind: .feed, startedAt: start, endedAt: end ?? start.addingTimeInterval(.minutes(20)),
                                   timeZoneID: "Europe/London", loggedBy: parentA, createdAt: start, modifiedAt: start, deletedAt: deletedAt),
                      payload: EventPayload(feed: FeedDetails(breast: breast ? [BreastSegment(side: .left)] : [], bottles: bottles)))
    }

    func weight(_ start: Date, _ grams: Int, id: String = UUID().uuidString) -> EventSnapshot {
        EventSnapshot(event: Event(id: id, babyID: baby, kind: .growth, startedAt: start, timeZoneID: "Europe/London",
                                   loggedBy: parentA, createdAt: start, modifiedAt: start),
                      payload: EventPayload(growth: GrowthDetails(weightGrams: grams)))
    }

    func days(_ snapshots: [EventSnapshot], birth: PlainDate? = date("2026-10-10"), zone: TimeZone = london,
              now: Date? = nil) -> [PerKiloDay] {
        perKiloDays(snapshots, babyID: baby, timeZone: zone, birthDate: birth, now: now ?? self.now)
    }

    @Test func theSevenWholeDaysEndYesterdayNewestFirst() {
        let result = days([feed(at(2026, 11, 1, 9), [Bottle(milk: .expressed, ml: 100)]),
                           feed(at(2026, 11, 29, 9), [Bottle(milk: .expressed, ml: 999)])])
        #expect(result.map(\.date.description) == ["2026-11-28", "2026-11-27", "2026-11-26", "2026-11-25",
                                                    "2026-11-24", "2026-11-23", "2026-11-22"])
        #expect(result.allSatisfy { $0.totalML == 0 }, "today's bottle is never counted")
    }

    @Test func daysBeforeTheFirstFeedAreLeftOut() {
        let result = days([feed(at(2026, 11, 26, 9), [Bottle(milk: .expressed, ml: 100)])])
        #expect(result.map(\.date.description) == ["2026-11-28", "2026-11-27", "2026-11-26"])
        #expect(days([]).isEmpty)
    }

    @Test func theNumberIsTheDaysBottlesPerKiloOfTheLastWeight() {
        let result = days([weight(at(2026, 11, 27, 10), 4650),
                           feed(at(2026, 11, 28, 2), [Bottle(milk: .expressed, ml: 120)]),
                           feed(at(2026, 11, 28, 6), [Bottle(milk: .expressed, ml: 600)]),
                           feed(at(2026, 11, 28, 9), [Bottle(milk: .formula, ml: nil)])])
        let yesterday = result[0]
        #expect(yesterday.totalML == 720)
        #expect(yesterday.bottles == 3)
        #expect(yesterday.bottlesWithoutAmount == 1)
        #expect(yesterday.weight?.grams == 4650)
        #expect(yesterday.weight?.date == date("2026-11-27"))
        #expect(yesterday.perKilo == 155, "720 ml over 4.65 kg is 154.8, shown whole")
    }

    @Test func theWeightIsTheLatestLoggedByTheEndOfTheDay() {
        let result = days([weight(at(2026, 11, 21, 10), 4450, id: "w1"),
                           weight(at(2026, 11, 27, 23, 50), 4650, id: "w2"),
                           weight(at(2026, 11, 29, 9), 4700, id: "w3"),
                           weight(at(2026, 11, 26, 8), 0, id: "w0"),
                           feed(at(2026, 11, 26, 9), [Bottle(milk: .expressed, ml: 600)]),
                           feed(at(2026, 11, 27, 9), [Bottle(milk: .expressed, ml: 600)]),
                           feed(at(2026, 11, 28, 9), [Bottle(milk: .expressed, ml: 600)])])
        #expect(result[0].weight?.id == "w2", "a weight logged later that night counts for that day, today's never")
        #expect(result[1].weight?.id == "w2")
        #expect(result[2].weight?.id == "w1", "a weight of 0 is left out")
    }

    @Test func twoWeightsOnOneDayTakeTheLaterByID() {
        let result = days([weight(at(2026, 11, 27, 10), 4600, id: "a"), weight(at(2026, 11, 27, 10), 4650, id: "b"),
                           feed(at(2026, 11, 28, 9), [Bottle(milk: .expressed, ml: 600)])])
        #expect(result[0].weight?.id == "b")
    }

    @Test func aCorrectionLaterTheSameDayWinsWhateverItsID() {
        let result = days([weight(at(2026, 11, 27, 9), 4500, id: "z"), weight(at(2026, 11, 27, 18), 4620, id: "a"),
                           feed(at(2026, 11, 28, 9), [Bottle(milk: .expressed, ml: 600)])])
        #expect(result[0].weight?.grams == 4620)
    }

    @Test func aBreastfeedWithNoSidesStillGetsTheNote() {
        let noSides = feed(at(2026, 11, 28, 4), [], id: "bf")
        let result = perKiloDays([noSides, feed(at(2026, 11, 28, 9), [Bottle(milk: .expressed, ml: 600)])], babyID: baby,
                                 timeZone: london, birthDate: date("2026-10-10"), now: now, isBreastfeed: { $0.id == "bf" })
        #expect(result[0].breastFeeds == 1)
    }

    @Test func aFeedWhoseDetailsCantBeReadIsCounted() {
        var unreadable = feed(at(2026, 11, 28, 4), [])
        unreadable.payload = nil
        let result = days([unreadable, feed(at(2026, 11, 28, 9), [Bottle(milk: .expressed, ml: 600)])])
        #expect(result[0].unreadableFeeds == 1)
        #expect(result[0].totalML == 600)
    }

    @Test func aBottleWithOnlyAMadeUpAmountIsNotCountedAsTakenWithoutOne() {
        let result = days([feed(at(2026, 11, 28, 9), [Bottle(milk: .expressed, madeUpML: 120), Bottle(milk: .expressed, ml: 60)])])
        #expect(result[0].takenWithoutMadeUp == 1)
        #expect(result[0].bottlesWithoutAmount == 1)
    }

    @Test func noWeightOrNoAmountGivesNoNumber() {
        #expect(days([feed(at(2026, 11, 28, 9), [Bottle(milk: .expressed, ml: 600)])])[0].perKilo == nil)
        let noAmount = days([weight(at(2026, 11, 20, 9), 4000), feed(at(2026, 11, 28, 9), [Bottle(milk: .expressed)])])
        #expect(noAmount[0].perKilo == nil)
        let leftWhole = days([weight(at(2026, 11, 20, 9), 4000),
                              feed(at(2026, 11, 28, 9), [Bottle(milk: .expressed, ml: 0, madeUpML: 120)])])
        #expect(leftWhole[0].perKilo == 0, "a bottle left whole is a measured 0")
    }

    @Test func breastfeedsAndMixedMilksAreCountedApart() {
        let result = days([weight(at(2026, 11, 20, 9), 4450),
                           feed(at(2026, 11, 22, 4), [Bottle(milk: .formula, ml: 120)]),
                           feed(at(2026, 11, 22, 8), [Bottle(milk: .expressed, ml: 560)], breast: true)])
        let sunday = try! #require(result.first { $0.date == date("2026-11-22") })
        #expect(sunday.formulaML == 120)
        #expect(sunday.expressedML == 560)
        #expect(sunday.breastFeeds == 1)
        #expect(sunday.formulaGuide)
        #expect(sunday.breastMilkGuide)
    }

    @Test func finishedBottlesCountOnlyBottlesWithBothAmounts() {
        let result = days([feed(at(2026, 11, 28, 1), [Bottle(milk: .expressed, ml: 120, madeUpML: 120),
                                                      Bottle(milk: .expressed, ml: 90, madeUpML: 120)]),
                           feed(at(2026, 11, 28, 5), [Bottle(milk: .expressed, ml: 0, madeUpML: 100),
                                                      Bottle(milk: .formula, ml: 60),
                                                      Bottle(milk: .formula)])])
        #expect(result[0].withBothAmounts == 3)
        #expect(result[0].finished == 1)
        #expect(result[0].withoutMadeUp == 2)
    }

    @Test func aRunningFeedFromYesterdayCountsOnItsStartDay() {
        var running = feed(at(2026, 11, 28, 23, 50), [Bottle(milk: .expressed, ml: 80)])
        running.event.endedAt = nil
        #expect(days([running])[0].totalML == 80)
    }

    @Test func deletedFeedsAndOnesAfterNowAreLeftOut() {
        let result = days([feed(at(2026, 11, 28, 9), [Bottle(milk: .expressed, ml: 100)], deletedAt: at(2026, 11, 28, 10)),
                           feed(at(2026, 11, 28, 10), [Bottle(milk: .expressed, ml: 50)])],
                          now: at(2026, 11, 29, 15, 20))
        #expect(result[0].totalML == 50)
        // The clock set back to yesterday: today's bottle is after "now" and left out.
        let setBack = days([feed(at(2026, 11, 27, 9), [Bottle(milk: .expressed, ml: 40)]),
                            feed(at(2026, 11, 29, 9), [Bottle(milk: .expressed, ml: 70)])], now: at(2026, 11, 28, 12))
        #expect(setBack.map(\.date.description) == ["2026-11-27"])
    }

    // MARK: Days and clocks

    @Test func daysRunMidnightToMidnightAcrossBothClockChanges() {
        // The clocks went back at 02:00 on 25 Oct 2026 and forward at 01:00 on 29 Mar 2026.
        let autumn = days([feed(at(2026, 10, 24, 23, 30), [Bottle(milk: .expressed, ml: 10)]),
                           feed(at(2026, 10, 25, 0, 30), [Bottle(milk: .expressed, ml: 20)]),
                           feed(at(2026, 10, 25, 23, 59), [Bottle(milk: .expressed, ml: 40)])],
                          birth: nil, now: at(2026, 10, 26, 9))
        #expect(autumn[0].date == date("2026-10-25"))
        #expect(autumn[0].totalML == 60)
        #expect(autumn[1].totalML == 10)
        let spring = days([feed(at(2026, 3, 28, 23, 45), [Bottle(milk: .expressed, ml: 10)]),
                           feed(at(2026, 3, 29, 3), [Bottle(milk: .expressed, ml: 20)])],
                          birth: nil, now: at(2026, 3, 30, 9))
        #expect(spring[0].totalML == 20)
        #expect(spring[1].totalML == 10)
    }

    @Test func aHalfHourTimeZoneSetsTheDays() {
        let adelaide = TimeZone(identifier: "Australia/Adelaide")!
        // 23:45 on 27 Nov in Adelaide, and 00:15 on 28 Nov there.
        let result = days([feed(at(2026, 11, 27, 23, 45, in: adelaide), [Bottle(milk: .expressed, ml: 10)]),
                           feed(at(2026, 11, 28, 0, 15, in: adelaide), [Bottle(milk: .expressed, ml: 20)])],
                          zone: adelaide, now: at(2026, 11, 29, 12, in: adelaide))
        #expect(result[0].date == date("2026-11-28"))
        #expect(result[0].totalML == 20)
        #expect(result[1].totalML == 10)
    }

    // MARK: Ages for the guide words

    @Test func theFormulaGuideStartsOnDay7AndEndsAt6Months() {
        func formulaDay(_ born: String, _ day: Date) -> Bool {
            days([feed(day, [Bottle(milk: .formula, ml: 60)])], birth: date(born), now: day.addingTimeInterval(.hours(24)))[0].formulaGuide
        }
        #expect(!formulaDay("2026-11-21", at(2026, 11, 27, 9)), "day 6")
        #expect(formulaDay("2026-11-21", at(2026, 11, 28, 9)), "day 7")
        #expect(formulaDay("2026-05-29", at(2026, 11, 28, 9)), "a day before 6 months")
        #expect(!formulaDay("2026-05-28", at(2026, 11, 28, 9)), "6 months to the day")
    }

    @Test func theBreastMilkGuideRunsFrom1To6CalendarMonths() {
        func breastDay(_ born: String, _ day: Date) -> Bool {
            days([feed(day, [Bottle(milk: .expressed, ml: 60)])], birth: date(born), now: day.addingTimeInterval(.hours(24)))[0].breastMilkGuide
        }
        #expect(!breastDay("2026-10-29", at(2026, 11, 28, 9)), "the day before one month")
        #expect(breastDay("2026-10-28", at(2026, 11, 28, 9)), "one month to the day")
        #expect(!breastDay("2026-01-31", at(2026, 2, 27, 9)))
        #expect(breastDay("2026-01-31", at(2026, 2, 28, 9)), "one month from 31 January is 28 February")
        #expect(breastDay("2024-01-31", at(2024, 2, 29, 9)), "or 29 February in a leap year")
    }

    @Test func noBirthDateGivesNoGuideWords() {
        let result = days([feed(at(2026, 11, 28, 9), [Bottle(milk: .formula, ml: 60), Bottle(milk: .expressed, ml: 60)])], birth: nil)
        #expect(!result[0].formulaGuide)
        #expect(!result[0].breastMilkGuide)
    }

    @Test func aGuideNeedsItsMilkThatDay() {
        let result = days([feed(at(2026, 11, 28, 9), [Bottle(milk: .expressed, ml: 60)])])
        #expect(!result[0].formulaGuide)
        #expect(result[0].breastMilkGuide)
    }

    @Test func addingMonthsKeepsTheDayOrTheMonthsLast() {
        #expect(date("2026-01-31").adding(months: 1) == date("2026-02-28"))
        #expect(date("2024-01-31").adding(months: 1) == date("2024-02-29"))
        #expect(date("2026-10-10").adding(months: 6) == date("2027-04-10"))
        #expect(date("2026-08-31").adding(months: 6) == date("2027-02-28"))
    }
}
