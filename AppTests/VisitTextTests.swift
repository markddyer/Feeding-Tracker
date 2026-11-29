import CoreGraphics
import PDFKit
import FeedingCore
import Foundation
import Testing
@testable import FeedingDev

/// The words and the paper of "For the health visitor" (`docs/planning/16-health-visitor-summary.md`):
/// facts only, never "normal", "enough", a target, a medicine amount or a dose.
@Suite("For the health visitor words")
struct VisitTextTests {
    let london = TimeZone(identifier: "Europe/London")!

    func at(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = london
        return calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    func event(_ start: Date, _ kind: EventKind, _ payload: EventPayload, end: Date? = nil) -> EventSnapshot {
        EventSnapshot(event: Event(id: UUID().uuidString, babyID: "b", kind: kind, startedAt: start, endedAt: end,
                                   timeZoneID: "Europe/London", loggedBy: "a", createdAt: start, modifiedAt: start),
                      payload: payload)
    }

    func formula(_ start: Date, _ ml: Int) -> EventSnapshot {
        event(start, .feed, EventPayload(feed: FeedDetails(bottles: [Bottle(milk: .formula, ml: ml)])))
    }

    /// Seven days of made-up log, 21 to 27 Nov, seen at 15:20 on the 28th.
    /// `dense`: a weight every day and six medicines, to crowd the page.
    func week(days: Int = 7, breast: Bool = true, sleep: Bool = true, dense: Bool = false) -> VisitSummary {
        var events: [EventSnapshot] = []
        for offset in 0..<days {
            let day = 28 - days + offset
            let (month, date) = day >= 1 ? (11, day) : (10, 31 + day)
            events.append(formula(at(month, date, 2), 90 + offset * 5))
            // A note that must never reach the summary or the paper.
            events.append(event(at(month, date, 9), .feed,
                                EventPayload(feed: FeedDetails(bottles: [Bottle(milk: .formula, ml: 100)]), note: "Secret note")))
            if dense {
                events.append(event(at(month, date, 7), .growth, EventPayload(growth: GrowthDetails(weightGrams: 3500 + offset * 20))))
                for name in ["Gripe water", "Infant drops", "Colic drops", "Cream", "Saline", "Probiotic"] {
                    events.append(event(at(month, date, 10), .medicine, EventPayload(medicine: MedicineDetails(name: name, amount: "2.5 ml"))))
                }
            }
            if breast {
                events.append(event(at(month, date, 6), .feed,
                                    EventPayload(feed: FeedDetails(breast: [BreastSegment(side: .left, durationSeconds: 900)]))))
            }
            events.append(event(at(month, date, 8), .nappy, EventPayload(nappy: NappyDetails(wee: true, poo: true, colour: .yellow))))
            events.append(event(at(month, date, 12), .nappy, EventPayload(nappy: NappyDetails(wee: true, poo: false))))
            if sleep { events.append(event(at(month, date, 13), .sleep, EventPayload(), end: at(month, date, 15, 30))) }
            events.append(event(at(month, date, 9, 5), .medicine, EventPayload(medicine: MedicineDetails(name: "Vitamin D", amount: "1 drop"))))
        }
        events.append(event(at(11, 19, 10), .growth, EventPayload(growth: GrowthDetails(weightGrams: 3800))))
        events.append(event(at(11, 26, 10), .growth, EventPayload(growth: GrowthDetails(weightGrams: 3980))))
        let today = PlainDate(at(11, 28, 15, 20), in: london)
        return visitSummary(events, babyID: "b", timeZone: london, dayHours: .standard,
                            from: today.adding(days: -days), to: today.adding(days: -1), now: at(11, 28, 15, 20))!
    }

    let about = VisitAbout(name: "Baby", birthDate: PlainDate("2026-10-24"), zone: TimeZone(identifier: "Europe/London")!,
                           made: Date(timeIntervalSince1970: 1_796_052_000))

    @Test func numbersAreShortAndPlain() {
        #expect(VisitText.count(7) == "7")
        #expect(VisitText.count(7.25) == "7.3")
        #expect(VisitText.count(2.5) == "2.5")
        #expect(VisitText.ml(362.4) == 362, "whole ml, as the table's days")
        #expect(VisitText.hours(15.5 * 3600) == "15.5h")
        #expect(VisitText.minutes(2520) == "42 min")
        #expect(VisitText.range("6", "8") == "(6 to 8)")
        #expect(VisitText.range("7", "7") == nil, "every day the same")
        #expect(VisitText.range("300", "300 ml") == nil)
    }

    @Test func theSpanStartsWhereTheSwitchSays() {
        let today = PlainDate("2026-11-28")!
        let first = PlainDate("2026-11-10")!
        #expect(VisitText.from(.week, picked: nil, today: today, first: first) == PlainDate("2026-11-21"))
        #expect(VisitText.from(.fortnight, picked: nil, today: today, first: first) == PlainDate("2026-11-14"))
        #expect(VisitText.from(.fromDate, picked: PlainDate("2026-11-15"), today: today, first: first) == PlainDate("2026-11-15"))
        #expect(VisitText.from(.fromDate, picked: PlainDate("2026-11-01"), today: today, first: first) == first,
                "no earlier than the first day logged")
        #expect(VisitText.from(.fromDate, picked: PlainDate("2026-11-28"), today: today, first: first) == PlainDate("2026-11-27"),
                "today isn't a whole day")
        #expect(VisitText.from(.fromDate, picked: nil, today: today, first: first) == PlainDate("2026-11-21"), "a week until one is picked")
    }

    @Test func theSubtitleNamesTheBabyTheAgeAndTheSpan() {
        let shown = week()
        let line = VisitText.subtitle(shown, about: about, today: PlainDate("2026-11-28")!)
        #expect(line.hasPrefix("Baby · 5 weeks old · "), "\(line)")
        #expect(line.hasSuffix(" · 7 days"), "\(line)")
        #expect(line.contains(" to "))
        let nameless = VisitAbout(name: "", birthDate: nil, zone: london, made: Date())
        #expect(!VisitText.subtitle(shown, about: nameless, today: PlainDate("2026-11-28")!).hasPrefix(" · "))
    }

    @Test func theBlocksHoldTheAveragesWithTheLowestAndHighestDay() throws {
        let blocks = VisitText.blocks(week(), zone: london)
        #expect(blocks.map(\.id) == ["feeds", "nappies", "sleep"])
        let feeds = try #require(blocks.first)
        #expect(feeds.lines.map(\.label) == ["Feeds a day", "Breastfeeds a day", "Bottles a day", "Longest time between feeds"])
        #expect(feeds.lines[0].value == "3")
        #expect(feeds.lines[0].note == nil, "3 every day: no brackets")
        #expect(feeds.lines[1].note == "· 15 min a day")
        #expect(feeds.lines[2].value == "205 ml", "(90…120 + 100) a day, to the nearest 5 ml")
        #expect(feeds.lines[2].note == "(190 to 220 ml)")
        let nappies = blocks[1]
        #expect(nappies.lines.map(\.label) == ["Wet a day", "Dirty a day", "Poo colours"])
        #expect(nappies.lines[2].colours == [PooColourCount(colour: .yellow, count: 7)])
        let sleep = blocks[2]
        #expect(sleep.lines.map(\.value) == ["2.5h", "2h 30m"])
    }

    @Test func aBottleOnlyLogHasNoBreastColumnAndNoSleepWithout() {
        let shown = week(breast: false, sleep: false)
        #expect(VisitText.columns(shown).map(\.id) == ["feeds", "bottles", "wet", "dirty"])
        #expect(!VisitText.blocks(shown, zone: london).map(\.id).contains("sleep"))
        #expect(VisitText.columns(week()).map(\.id) == ["feeds", "bottles", "breast", "wet", "dirty", "asleep"])
    }

    /// Medicines by name and count; never the amount ("1 drop") or a dose.
    @Test func medicinesNeverShowTheirAmount() {
        let block = VisitText.medicinesBlock(week())
        #expect(block.lines.map(\.label) == ["Vitamin D"])
        #expect(block.lines.map(\.value) == ["7 times"])
        #expect(block.lines.map(\.note) == ["· on 7 days"])
        #expect(!block.lines.map { "\($0.label) \($0.value) \($0.note ?? "")" }.joined().contains("drop"))
    }

    @Test func theWeightChangeIsAPlainDifference() {
        let block = VisitText.growthBlock(week(), zone: london)
        #expect(block.lines.count == 2, "the weight in the span, then the change")
        #expect(block.lines.last?.value.hasPrefix("+ 180 g since ") == true)
    }

    /// No verdict words anywhere the page or the paper writes.
    @Test func noVerdictWords() {
        let shown = week()
        let blocks = VisitText.blocks(shown, zone: london) + [VisitText.growthBlock(shown, zone: london), VisitText.medicinesBlock(shown)]
        let columns = VisitText.columns(shown)
        let words = blocks.flatMap { [$0.title] + $0.lines.flatMap { [$0.label, $0.value, $0.note ?? "", $0.spoken] } }
            + columns.map(\.heading) + shown.days.map { VisitText.daySentence($0, columns: columns) }
            + [VisitText.averageSentence(shown, columns: columns), VisitText.subtitle(shown, about: about, today: PlainDate("2026-11-28")!),
               VisitText.title, VisitText.tileLine, VisitText.footnote, VisitText.nothingYet, VisitText.paperFoot,
               VisitText.fromOurLog, VisitText.born(about, on: PlainDate("2026-11-28")!) ?? ""]
        let found = words.joined(separator: " ").lowercased().split { !$0.isLetter }
        for word in ["normal", "enough", "too", "good", "bad", "low", "high", "target", "healthy", "concern", "worry", "should",
                     "more", "less", "over", "under", "limit", "missed", "due", "overdue", "gain", "loss", "dose"] {
            #expect(!found.contains(Substring(word)), "\(word)")
        }
    }

    @Test func theFileIsNamedForTheBabyAndTheSpan() {
        let name = VisitText.fileName(week(), about: about)
        #expect(name.hasPrefix("Baby, "))
        #expect(name.hasSuffix(" 2026.pdf"))
        #expect(name.contains(" to "))
    }

    /// Every page's parts fit in its room, every day is in the table once (newest first), and the
    /// averages close the table (Codex review, 2 and 14).
    @MainActor func checkPlan(_ summary: VisitSummary) -> [[VisitPaper.Section]] {
        let pages = VisitPaper.plan(summary, about: about)
        for (index, page) in pages.enumerated() {
            let used = page.map { VisitPaper.measure(VisitPaperSection(section: $0, summary: summary, about: about)) }.reduce(0, +)
                + CGFloat(page.count - 1) * VisitPaper.gap
            #expect(used <= VisitPaper.room, "page \(index + 1) holds \(used) of \(VisitPaper.room) points")
        }
        let tables = pages.flatMap { $0 }.compactMap { section -> ([VisitDay], Bool)? in
            if case .table(let days, let average) = section { return (days, average) }
            return nil
        }
        #expect(tables.flatMap(\.0).map(\.date) == summary.days.reversed().map(\.date), "every day once, newest first")
        #expect(tables.map(\.1) == tables.indices.map { $0 == tables.count - 1 }, "the averages close the table")
        #expect(pages.first?.first == .top)
        return pages
    }

    /// Up to 14 days on one A4 page; more go on over the pages after.
    @MainActor @Test func thePaperIsPlannedSoEveryPartFits() {
        #expect(checkPlan(week()).count == 1)
        #expect(checkPlan(week(days: 14)).count == 1)
        let month = checkPlan(week(days: 30))
        #expect(month.count == 2)
        #expect(month.dropFirst().allSatisfy { $0.first == .tableTitle }, "a table going on has its title")
        #expect(checkPlan(week(days: 41)).count >= 2)
        #expect(checkPlan(week(days: 14, dense: true)).count >= 1, "a crowded fortnight still fits")
    }

    /// The PDF's own words: A4 pages, the foot on each, the oldest day in the table, and never a
    /// note or a medicine's amount (Codex review, 14).
    @MainActor @Test func thePDFHoldsEveryDayAndNoNotesOrAmounts() throws {
        for (days, dense) in [(7, false), (14, true), (41, false)] {
            let summary = week(days: days, dense: dense)
            let data = try VisitSummaryPDF(summary: summary, about: about).data()
            let document = try #require(PDFDocument(data: data))
            #expect(document.pageCount == VisitPaper.plan(summary, about: about).count)
            var text = ""
            for index in 0..<document.pageCount {
                let page = try #require(document.page(at: index))
                #expect(page.bounds(for: .mediaBox).size == CGSize(width: 595, height: 842))
                let words = page.string ?? ""
                #expect(words.contains("Not a medical record."), "the foot on page \(index + 1) of \(days) days")
                text += words + "\n"
            }
            let oldest = try #require(summary.days.first)
            #expect(text.contains(VisitText.shortDay(oldest.date, zone: london)), "the oldest day, \(days) days")
            #expect(text.contains("A day"))
            #expect(!text.contains("Secret note"))
            #expect(!text.contains("1 drop"))
            #expect(!text.contains("2.5 ml"))
        }
    }
}
