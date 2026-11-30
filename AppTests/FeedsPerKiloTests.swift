import FeedingCore
import FeedingInsights
import Foundation
import Testing
@testable import FeedingDev

/// Feeds per kilo, finished bottles and the growth chart in the app (`docs/planning/18-feeds-per-kilo.md`):
/// the words (facts only), the bottle amounts, and the private files when this Mac has them (FP10).
@Suite("Feeds per kilo in the app")
struct FeedsPerKiloTests {
    func day(_ date: String, expressed: Int = 0, formula: Int = 0, bottles: Int = 2, noAmount: Int = 0, breast: Int = 0,
             finished: Int = 0, both: Int = 0, noMadeUp: Int = 0, grams: Int? = 4650) -> PerKiloDay {
        var day = PerKiloDay(date: PlainDate(date)!)
        day.expressedML = expressed
        day.formulaML = formula
        day.bottles = bottles
        day.expressedBottles = expressed > 0 ? bottles : 0
        day.formulaBottles = formula > 0 ? 1 : 0
        day.bottlesWithoutAmount = noAmount
        day.breastFeeds = breast
        day.finished = finished
        day.withBothAmounts = both
        day.withoutMadeUp = noMadeUp
        day.weight = grams.map { PerKiloWeight(id: "w", grams: $0, date: PlainDate("2026-11-27")!) }
        return day
    }

    @Test func yesterdaysLinesNameTheMilkWeightAndFinishedBottles() {
        let lines = PerKiloText.dayLines(day("2026-11-28", expressed: 720, bottles: 8, breast: 1, finished: 6, both: 8))
        #expect(lines == ["Expressed 720 ml · last weight 4.65 kg on 27 Nov", "Finished 6 of 8 bottles", PerKiloText.breastNote])
    }

    @Test func noNumberSaysWhy() {
        #expect(PerKiloText.noNumber(day("2026-11-28", bottles: 0)) == "No bottles logged yesterday.")
        #expect(PerKiloText.noNumber(day("2026-11-28", expressed: 0, bottles: 2, noAmount: 2)) == "No bottle amounts logged yesterday.")
        #expect(PerKiloText.noNumber(day("2026-11-28", expressed: 500, grams: nil)) == "Log a weight to see ml per kg.")
    }

    @Test func theTableDaysAreShortAndRight() {
        #expect(PerKiloText.shortDay(PlainDate("2026-11-28")!) == "Sat 28")
        #expect(PerKiloText.shortDay(PlainDate("2026-11-22")!) == "Sun 22")
        #expect(PerKiloText.shortDay(PlainDate("2027-01-01")!) == "Fri 1")
        #expect(PerKiloText.kilograms(4650) == "4.65 kg")
        #expect(PerKiloText.kilograms(4000) == "4 kg")
    }

    /// No verdict words anywhere the per-kilo part writes (the guides' own words are quoted from
    /// their pages and not checked here).
    @Test func noVerdictWords() {
        let days = [day("2026-11-28", expressed: 720, bottles: 8, breast: 1, finished: 6, both: 8, noMadeUp: 1),
                    day("2026-11-27", expressed: 600, formula: 120, bottles: 7, noAmount: 1),
                    day("2026-11-26", bottles: 0, grams: nil)]
        let words = days.flatMap { PerKiloText.dayLines($0) + [PerKiloText.daySentence($0), PerKiloText.noNumber($0)] }
            + PerKiloText.tableNotes(days) + [PerKiloText.label, PerKiloText.breastNote, PerKiloText.waitingForTick]
            + GrowthChart.allCases.map(GrowthText.choice) + [GrowthText.tileAbout(.girls), GrowthText.pageAbout(.boys)]
        let found = words.joined(separator: " ").lowercased().split { !$0.isLetter }
        for word in ["normal", "enough", "too", "good", "bad", "low", "high", "target", "healthy", "concern", "worry", "should",
                     "more", "less", "over", "under", "limit", "missed", "due", "overdue", "gain", "loss", "dose", "overfed", "underfed"] {
            #expect(!found.contains(Substring(word)), "\(word)")
        }
    }

    @Test func theLatestWeightsPlaceReadsTheRedBooksWay() {
        let nine = CentileLine.nine
        #expect(GrowthText.position(.on(nine[2])) == "On the 9th")
        #expect(GrowthText.position(.between(nine[3], nine[4])) == "25th–50th")
        #expect(GrowthText.position(.between(nine[3], nine[4]), spoken: true) == "between the 25th and 50th")
        #expect(GrowthText.position(.below(nine[0])) == "Below the 0.4th")
        #expect(GrowthText.position(.above(nine[8])) == "Above the 99.6th")
    }

    @Test func aBottlesAmountsReadAsTakenOfMadeUp() {
        #expect(HomeText.bottleAmount(Bottle(milk: .expressed, ml: 90, madeUpML: 120)) == "90 of 120 ml")
        #expect(HomeText.bottleAmount(Bottle(milk: .expressed, ml: 90)) == "90 ml")
        #expect(HomeText.bottleAmount(Bottle(milk: .expressed, madeUpML: 120)) == "120 ml made up")
        #expect(HomeText.bottleAmount(Bottle(milk: .expressed)) == nil)
        #expect(HomeText.bottleChip(Bottle(milk: .formula, ml: 0, madeUpML: 60), detailed: true).text == "Formula 0 of 60 ml")
    }

    @Test func whatWasLeftNeverPassesWhatWasMadeUp() {
        #expect(LeftWheel.amounts(madeUp: 20) == [5, 10, 15, 20])
        #expect(LeftWheel.amounts(madeUp: 22) == [5, 10, 15, 20, 22])
        #expect(LeftWheel.amounts(madeUp: 3) == [3])
    }

    // MARK: The private files, when this Mac has them (FP10)

    @Test(.enabled(if: !FeedGuides.all.isEmpty, "this build has no feed guides (CI)"))
    func theTwoGuidesAreTheRightWords() throws {
        let formula = try #require(FeedGuides.guide(for: .formula))
        let breast = try #require(FeedGuides.guide(for: .expressed))
        #expect(formula.publisher == "NHS 111 Wales")
        #expect(formula.sections.flatMap(\.paragraphs).contains { $0.contains("150 to 200ml per kilo of their weight a day") })
        #expect(breast.publisher == "HSE, Ireland's health service")
        #expect(breast.sections.flatMap(\.paragraphs).contains { $0.contains("about 750ml a day") })
        #expect(Set(FeedGuides.all.map(\.id)).isDisjoint(with: Set(NHSPassages.all.map(\.id))), "never one of the AI's passages")
        #expect(FeedGuides.all.allSatisfy { PlainDate($0.copiedOn) != nil && URL(string: $0.url) != nil })
    }

    /// Checked against the WHO's own published weights for age (medians and ±2 SD), independent of
    /// the file's L, M and S (Codex review of the plan, 12).
    @Test(.enabled(if: GrowthData.isAvailable, "this build has no WHO data (CI)"))
    func theWHODataGivesThePublishedWeights() throws {
        let girls = try #require(GrowthData.table(.girls)), boys = try #require(GrowthData.table(.boys))
        func kg(_ table: WeightForAge, day: Int, z: Double) -> Double { table.lms(day: day)?.value(atZ: z) ?? 0 }
        #expect(abs(kg(girls, day: 0, z: 0) - 3.2) < 0.05)
        #expect(abs(kg(girls, day: 0, z: -2) - 2.4) < 0.05)
        #expect(abs(kg(girls, day: 0, z: 2) - 4.2) < 0.06)
        #expect(abs(kg(girls, day: 183, z: 0) - 7.3) < 0.06)
        #expect(abs(kg(girls, day: 365, z: 0) - 8.9) < 0.06)
        #expect(abs(kg(boys, day: 0, z: 0) - 3.3) < 0.06)
        #expect(abs(kg(boys, day: 183, z: 0) - 7.9) < 0.06)
        #expect(abs(kg(boys, day: 365, z: 0) - 9.6) < 0.06)
        #expect(girls.lastDay >= 730)
    }
}
