import Foundation
import Testing
@testable import FeedingCore

/// The growth chart's lines (`docs/planning/18-feeds-per-kilo.md`, FP1 C, FP4 A; Codex's review of
/// the plan, 12 to 14). The WHO's own data is private (FP10), so these tests use made-up L, M and S
/// values in the same layout; the app's tests check the real file when it is on the Mac.
@Suite("Growth chart lines")
struct GrowthCentilesTests {
    /// Made-up rows in the WHO file's layout, for both sexes, days 0 to 20.
    var madeUpFile: String {
        var lines = ["sex\tage\tl\tm\ts"]
        for sex in [1, 2] {
            for day in 0...20 {
                let m = (sex == 1 ? 3.3 : 3.2) + Double(day) * 0.03
                lines.append("\(sex)\t\(day)\t0.2\t\(m)\t0.14")
            }
        }
        return lines.joined(separator: "\n")
    }

    @Test func theNineLinesUseTheUKChartsOwnZScores() {
        #expect(CentileLine.nine.map(\.name) == ["0.4th", "2nd", "9th", "25th", "50th", "75th", "91st", "98th", "99.6th"])
        #expect(CentileLine.nine.map(\.z) == [-2.67, -2, -1.33, -0.67, 0, 0.67, 1.33, 2, 2.67])
    }

    @Test func aWeightsPositionIsReadTheRedBooksWay() throws {
        let girls = try #require(WeightForAge.read(madeUpFile, chart: .girls))
        let day = 16
        let lms = try #require(girls.lms(day: day))
        func kg(_ z: Double) -> Double { lms.value(atZ: z)! }
        #expect(abs(try #require(girls.z(kilograms: kg(1.1), day: day)) - 1.1) < 1e-9, "the inverse of the formula")
        #expect(girls.position(kilograms: kg(0), day: day) == .on(CentileLine.nine[4]))
        #expect(girls.position(kilograms: kg(0.1), day: day) == .on(CentileLine.nine[4]), "close to the 50th is on it")
        #expect(girls.position(kilograms: kg(-0.4), day: day) == .between(CentileLine.nine[3], CentileLine.nine[4]))
        #expect(girls.position(kilograms: kg(1.7), day: day) == .between(CentileLine.nine[6], CentileLine.nine[7]))
        #expect(girls.position(kilograms: kg(-3.2), day: day) == .below(CentileLine.nine[0]))
        #expect(girls.position(kilograms: kg(3.2), day: day) == .above(CentileLine.nine[8]))
        #expect(girls.position(kilograms: 3.3, day: 13) == nil, "no lines before 2 weeks")
        #expect(girls.position(kilograms: 3.3, day: 40) == nil, "nor past the data")
    }

    @Test func anLOfZeroInvertsWithTheLog() throws {
        let data = WeightForAge(chart: .girls, days: Array(repeating: LMS(l: 0, m: 4, s: 0.1), count: 20))
        #expect(abs(try #require(data.z(kilograms: 4 * exp(0.2), day: 15)) - 2) < 1e-9)
    }

    @Test func theChartsDrawEveryOtherLineEvenlySpaced() {
        #expect(CentileLine.shown.map(\.name) == ["0.4th", "9th", "50th", "91st", "99.6th"])
        let gaps = zip(CentileLine.shown.dropFirst(), CentileLine.shown).map { $0.z - $1.z }
        #expect(gaps.allSatisfy { abs($0 - 1.335) < 0.01 })
    }

    @Test func theLMSFormulaGivesMAtZeroAndRisesWithZ() throws {
        let lms = LMS(l: 0.2304, m: 3.5693, s: 0.14339)
        #expect(lms.value(atZ: 0) == 3.5693)
        let low = try #require(lms.value(atZ: -2)), high = try #require(lms.value(atZ: 2))
        #expect(low < 3.5693 && high > 3.5693)
        // M·(1 + L·S·z)^(1/L) by hand for z = 2.
        let byHand = 3.5693 * pow(1 + 0.2304 * 0.14339 * 2, 1 / 0.2304)
        #expect(abs(high - byHand) < 1e-12)
    }

    @Test func anLOfZeroUsesTheExponential() throws {
        let lms = LMS(l: 0, m: 4, s: 0.1)
        #expect(abs(try #require(lms.value(atZ: 1)) - 4 * exp(0.1)) < 1e-12)
    }

    @Test func aValueOutsideTheFormulasRangeIsNil() {
        #expect(LMS(l: 2, m: 4, s: 0.5).value(atZ: -3) == nil)
        #expect(LMS(l: 0.2, m: 0, s: 0.1).value(atZ: 0) == nil)
    }

    @Test func theFileIsReadBySexAndDay() throws {
        let girls = try #require(WeightForAge.read(madeUpFile, chart: .girls))
        let boys = try #require(WeightForAge.read(madeUpFile, chart: .boys))
        #expect(girls.lastDay == 20)
        #expect(girls.lms(day: 0)?.m == 3.2)
        #expect(boys.lms(day: 0)?.m == 3.3)
        #expect(WeightForAge.read(madeUpFile, chart: .off) == nil)
        #expect(WeightForAge.read("", chart: .girls) == nil)
    }

    @Test func aGapInTheDaysEndsTheData() throws {
        let gappy = "sex\tage\tl\tm\ts\n2\t0\t0.2\t3.2\t0.14\n2\t1\t0.2\t3.21\t0.14\n2\t3\t0.2\t3.25\t0.14"
        #expect(try #require(WeightForAge.read(gappy, chart: .girls)).lastDay == 1)
    }

    @Test func theLinesStartAt2WeeksAndEndWithTheData() throws {
        let girls = try #require(WeightForAge.read(madeUpFile, chart: .girls))
        let median = CentileLine.nine[4]
        #expect(girls.kilograms(median, day: 13) == nil)
        #expect(girls.kilograms(median, day: 14) == 3.2 + 14 * 0.03)
        #expect(girls.kilograms(median, day: 20) != nil)
        #expect(girls.kilograms(median, day: 21) == nil)
    }

    @Test func eachLineIsAboveTheOneBefore() throws {
        let girls = try #require(WeightForAge.read(madeUpFile, chart: .girls))
        let values = CentileLine.nine.compactMap { girls.kilograms($0, day: 16) }
        #expect(values.count == 9)
        #expect(values == values.sorted())
    }

    @Test func theChartChoiceIsAHouseholdSetting() {
        var data = HouseholdData()
        #expect(data.growthChart == nil, "not chosen yet")
        data.setGrowthChart(.girls, now: at(2026, 11, 30, 9))
        #expect(data.growthChart == .girls)
        let record = data.plainRecord(.setting, SettingKey.growthChart)
        data.setGrowthChart(.girls, now: at(2026, 11, 30, 10))
        #expect(data.plainRecord(.setting, SettingKey.growthChart) == record, "the same choice again changes nothing")
        data.setGrowthChart(.off, now: at(2026, 11, 30, 11))
        #expect(data.growthChart == .off)
    }

    @Test func ageInDaysCountsFromTheBirthDate() {
        #expect(ageInDays(on: date("2026-11-29"), birthDate: date("2026-10-10")) == 50)
        #expect(ageInDays(on: date("2024-03-01"), birthDate: date("2024-02-29")) == 1)
        #expect(ageInDays(on: date("2026-10-09"), birthDate: date("2026-10-10")) == nil)
    }
}
