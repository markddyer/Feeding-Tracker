import Foundation
import Testing
import FeedingCore
@testable import FeedingInsights

/// The AI sees none of `docs/planning/18-feeds-per-kilo.md` (FP1 and Codex's review of the plan,
/// 11): no made-up amount, no guide or its tick, no growth chart choice, no centile. What a card and
/// an Ask question would send is checked as the text that goes.
@Suite("Feeds per kilo: nothing reaches the AI")
struct FeedsPerKiloPrivacyTests {
    let now = at(2026, 11, 22, 10)

    /// Thirteen steady days whose bottles were made up with an amount no other number matches (293 ml).
    var data: HouseholdData {
        let entries = loggedDays(from: date("2026-11-09"), feeds: Array(repeating: 8, count: 13)).map { snapshot -> EventSnapshot in
            var copy = snapshot
            if copy.payload?.feed?.bottles.isEmpty == false { copy.payload?.feed?.bottles[0].madeUpML = 293 }
            return copy
        }
        var data = household(entries)
        data.setGrowthChart(.girls, now: now)
        for id in ["feedGuide-formula-nhs111wales", "feedGuide-breastmilk-hse"] {
            data.setPassageCheck(id, checkedOn: date("2026-11-21"), by: parentA, now: now)
        }
        return data
    }

    func leaks(_ text: String) -> [String] {
        ["293", "madeUp", "feedGuide", "growthChart", "girls", "centile", "perKilo", "HSE", "Wales"].filter { text.contains($0) }
    }

    @Test func aCardsRequestHoldsNoneOfIt() throws {
        let data = data
        #expect(data.events.values.contains { $0.snapshot.payload?.feed?.bottles.first?.madeUpML == 293 })
        let request = try #require(InsightCards.preview(.morning, data: data, babyID: baby, now: now))
        let zone = data.householdSettings.timeZone
        #expect(leaks(InsightCards.json(request, timeZone: zone)) == [])
        #expect(leaks(InsightCards.readablePrompt(request, timeZone: zone)) == [])
    }

    @Test func anAskQuestionsRequestHoldsNoneOfIt() {
        let data = data
        let (request, offered) = InsightQuestions.request("How much milk should she have?", earlier: nil, data: data,
                                                          babyID: baby, now: now)
        #expect(!offered.contains { $0.hasPrefix("feedGuide") })
        #expect(leaks(InsightQuestions.prompt(request, timeZone: data.householdSettings.timeZone)) == [])
    }
}
