import Foundation
import Testing
@testable import FeedingCore

/// The whole log as a spreadsheet (`docs/planning/17-whole-log-export.md`): one CSV line per entry,
/// oldest first, on the household's clock, with notes and who logged and did each entry.
@Suite("The whole log as a spreadsheet")
struct LogExportTests {
    let names: [MemberID: String] = [parentA: "Sam", parentB: "Alex"]

    func csv(_ events: [EventSnapshot], zone: TimeZone = london, doneBy: [String: MemberID] = [:]) -> [[String]] {
        let text = logExportCSV(events, babyID: baby, timeZone: zone, names: names, doneBy: { doneBy[$0] })
        #expect(text.hasSuffix("\r\n"))
        let rows = Self.parse(text)
        #expect(rows.allSatisfy { $0.count == 18 }, "every line has the 18 columns")
        return rows
    }

    /// A CSV reader for the tests, over the whole text by Unicode scalar (RFC 4180): commas, CRLF
    /// line ends, and quoted cells with doubled quotes and line breaks inside them.
    static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], cell = "", quoted = false
        var scalars = Array(text.unicodeScalars)[...]
        while let scalar = scalars.popFirst() {
            if quoted {
                if scalar == "\"" {
                    if scalars.first == "\"" { cell.unicodeScalars.append("\""); scalars.removeFirst() } else { quoted = false }
                } else { cell.unicodeScalars.append(scalar) }
            } else if scalar == "\"" {
                quoted = true
            } else if scalar == "," {
                row.append(cell)
                cell = ""
            } else if scalar == "\r", scalars.first == "\n" {
                scalars.removeFirst()
                rows.append(row + [cell])
                row = []
                cell = ""
            } else {
                cell.unicodeScalars.append(scalar)
            }
        }
        return rows
    }

    func column(_ rows: [[String]], _ name: String, row: Int) -> String {
        rows[row][logExportColumns.firstIndex(of: name)!]
    }

    func event(_ start: Date, _ kind: EventKind, end: Date? = nil, id: String = UUID().uuidString, by: MemberID = parentA,
               babyID: String = baby, deletedAt: Date? = nil, payload: EventPayload? = EventPayload()) -> EventSnapshot {
        EventSnapshot(event: Event(id: id, babyID: babyID, kind: kind, startedAt: start, endedAt: end, timeZoneID: "Europe/London",
                                   loggedBy: by, createdAt: start, modifiedAt: start, deletedAt: deletedAt),
                      payload: payload)
    }

    @Test func theHeaderNamesEveryColumn() {
        let rows = csv([])
        #expect(rows == [logExportColumns])
    }

    @Test func aFeedHasItsSidesBottlesAndMinutes() {
        let feed = EventPayload(feed: FeedDetails(breast: [BreastSegment(side: .left, durationSeconds: 600),
                                                           BreastSegment(side: .right, durationSeconds: 450)],
                                                  bottles: [Bottle(milk: .formula, ml: 60), Bottle(milk: .expressed, ml: nil)]),
                                note: "Sleepy, then hungry")
        let rows = csv([event(at(2026, 11, 27, 2, 10), .feed, end: at(2026, 11, 27, 2, 35), id: "f1", by: parentB, payload: feed)],
                       doneBy: ["f1": parentA])
        #expect(rows.count == 2)
        #expect(rows[1] == ["2026-11-27", "02:10", "02:35", "25", "Feed", "Left, right; formula 60 ml; expressed milk",
                            "60", "", "10", "8", "", "", "", "", "Sleepy, then hungry", "Alex", "Sam", ""])
    }

    /// A bottle's made-up amount (`18-feeds-per-kilo.md`, FP5): "90 of 120 ml" in Details, the
    /// amounts taken in the milk columns, 0 kept as 0, and the made-up total in the last column.
    @Test func madeUpAmountsAreKeptWithTheirBottles() {
        let feed = EventPayload(feed: FeedDetails(bottles: [Bottle(milk: .expressed, ml: 90, madeUpML: 120),
                                                            Bottle(milk: .formula, ml: 0, madeUpML: 60),
                                                            Bottle(milk: .expressed, ml: nil, madeUpML: 100),
                                                            Bottle(milk: .expressed, ml: 30)]))
        let rows = csv([event(at(2026, 11, 29, 4), .feed, end: at(2026, 11, 29, 4, 30), payload: feed)])
        #expect(column(rows, "Details", row: 1)
                == "Expressed milk 90 of 120 ml; formula 0 of 60 ml; expressed milk, 100 ml made up; expressed milk 30 ml")
        #expect(column(rows, "Formula ml", row: 1) == "0")
        #expect(column(rows, "Expressed ml", row: 1) == "120")
        #expect(column(rows, "Made up ml", row: 1) == "280")
        #expect(logExportColumns.last == "Made up ml", "added at the end, so the first 17 columns stay where they were")
    }

    @Test func linesAreOldestFirstAndLeaveOutDeletedEntriesAndOtherBabies() {
        let rows = csv([event(at(2026, 11, 27, 9), .bath),
                        event(at(2026, 11, 26, 9), .nappy, payload: EventPayload(nappy: NappyDetails(wee: true, poo: false))),
                        event(at(2026, 11, 26, 10), .bath, deletedAt: at(2026, 11, 26, 11)),
                        event(at(2026, 11, 26, 11), .bath, babyID: "baby-2")])
        #expect(rows.dropFirst().map { $0[4] } == ["Nappy", "Bath"])
        #expect(rows[1][5] == "Wee")
    }

    /// A sleep over midnight carries its end's date; one still running has no end.
    @Test func sleepsAcrossMidnightAndStillRunning() {
        let rows = csv([event(at(2026, 11, 26, 22), .sleep, end: at(2026, 11, 27, 5, 40)),
                        event(at(2026, 11, 27, 13), .sleep)])
        #expect(column(rows, "End", row: 1) == "2026-11-27 05:40")
        #expect(column(rows, "Minutes", row: 1) == "460")
        #expect(column(rows, "End", row: 2) == "")
        #expect(column(rows, "Minutes", row: 2) == "")
        #expect(column(rows, "Details", row: 2) == "Still asleep")
    }

    /// The night the clocks go back (25 Oct 2026): 00:30 to 02:30 on the clock is 3 real hours.
    @Test func minutesAreRealTimeOverAClockChange() {
        let rows = csv([event(at(2026, 10, 25, 0, 30), .sleep, end: at(2026, 10, 25, 2, 30))])
        #expect(column(rows, "Start", row: 1) == "00:30")
        #expect(column(rows, "End", row: 1) == "02:30")
        #expect(column(rows, "Minutes", row: 1) == "180")
    }

    /// Times are on the household's clock: a 30-minute time zone, whatever the phone's.
    @Test func timesAreOnTheHouseholdsClock() throws {
        let kolkata = try #require(TimeZone(identifier: "Asia/Kolkata"))
        let rows = csv([event(at(2026, 11, 26, 23, 45, in: kolkata), .bath)], zone: kolkata)
        #expect(column(rows, "Date", row: 1) == "2026-11-26")
        #expect(column(rows, "Start", row: 1) == "23:45")
        let london = csv([event(at(2026, 11, 26, 23, 45, in: kolkata), .bath)])
        #expect(column(london, "Start", row: 1) == "18:15")
    }

    @Test func nappiesGrowthMedicinesPumpingAndFirsts() {
        let rows = csv([
            event(at(2026, 11, 27, 8), .nappy, payload: EventPayload(nappy: NappyDetails(wee: true, poo: true, colour: .yellow, consistency: .loose))),
            event(at(2026, 11, 27, 9), .growth, payload: EventPayload(growth: GrowthDetails(weightGrams: 3980, lengthMM: 540, headMM: 375))),
            event(at(2026, 11, 27, 10), .medicine, payload: EventPayload(medicine: MedicineDetails(name: "Vitamin D", amount: "1 drop"))),
            event(at(2026, 11, 27, 11), .pump, end: at(2026, 11, 27, 11, 20),
                  payload: EventPayload(pump: PumpDetails(side: .both, leftML: 60, rightML: 50))),
            event(at(2026, 11, 27, 12), .milestone, payload: EventPayload(milestone: MilestoneDetails(title: "First smile"))),
        ])
        #expect(column(rows, "Details", row: 1) == "Wee and poo, yellow, loose")
        #expect(column(rows, "Weight kg", row: 2) == "3.980")
        #expect(column(rows, "Length cm", row: 2) == "54.0")
        #expect(column(rows, "Head cm", row: 2) == "37.5")
        #expect(column(rows, "Details", row: 3) == "Vitamin D, 1 drop")
        #expect(column(rows, "Details", row: 4) == "Left 60 ml, right 50 ml")
        #expect(column(rows, "Pumped ml", row: 4) == "110")
        #expect(column(rows, "Kind", row: 5) == "First")
        #expect(column(rows, "Details", row: 5) == "First smile")
    }

    /// A newer app version's kind and details are kept as a line under its own name, and say so,
    /// whether or not this version could read its payload (Codex review, 5).
    @Test func entriesFromANewerVersionStillHaveALine() {
        let rows = csv([event(at(2026, 11, 27, 8), "tummyTime", payload: nil),
                        event(at(2026, 11, 27, 9), "tummyTime", payload: EventPayload(note: "On the mat")),
                        event(at(2026, 11, 27, 10), .feed, payload: nil)])
        #expect((1...3).map { column(rows, "Kind", row: $0) } == ["tummyTime", "tummyTime", "Feed"])
        #expect((1...3).allSatisfy { column(rows, "Details", row: $0) == "Details from a newer app version" })
        #expect(column(rows, "Note", row: 2) == "On the mat")
    }

    /// Whole grams and millimetres, with nothing rounded away; a side timed at 0 says 0 (Codex
    /// review, 3).
    @Test func numbersKeepWhatWasLogged() {
        let rows = csv([event(at(2026, 11, 27, 9), .growth, payload: EventPayload(growth: GrowthDetails(weightGrams: 3981, lengthMM: 545))),
                        event(at(2026, 11, 27, 10), .feed, end: at(2026, 11, 27, 10, 5),
                              payload: EventPayload(feed: FeedDetails(breast: [BreastSegment(side: .left, durationSeconds: 0),
                                                                               BreastSegment(side: .right)])))])
        #expect(column(rows, "Weight kg", row: 1) == "3.981")
        #expect(column(rows, "Length cm", row: 1) == "54.5")
        #expect(column(rows, "Left breast min", row: 2) == "0")
        #expect(column(rows, "Right breast min", row: 2) == "", "a side with no time logged is blank")
        #expect(fixedPoint(42, places: 3) == "0.042")
    }

    /// A clock set back so an end was saved before its start: no length rather than a false one
    /// (Codex review, 4).
    @Test func anEndBeforeItsStartHasNoLength() {
        let rows = csv([event(at(2026, 11, 27, 10), .feed, end: at(2026, 11, 27, 9, 45), payload: EventPayload(feed: FeedDetails()))])
        #expect(column(rows, "End", row: 1) == "09:45")
        #expect(column(rows, "Minutes", row: 1) == "")
    }

    /// The night the clocks go forward (29 Mar 2026): 00:30 to 03:30 on the clock is 2 real hours.
    @Test func minutesAreRealTimeWhenTheClocksGoForward() {
        let rows = csv([event(at(2026, 3, 29, 0, 30), .sleep, end: at(2026, 3, 29, 3, 30))])
        #expect(column(rows, "Minutes", row: 1) == "120")
    }

    /// Commas, quotes and line breaks stay inside their cell; a cell that looks like a formula
    /// starts with an apostrophe.
    @Test func cellsAreQuotedAndNeverRunAsFormulas() {
        let note = "Fed at \"6\", then\r\nslept; well"
        let rows = csv([event(at(2026, 11, 27, 8), .bath, payload: EventPayload(note: note)),
                        event(at(2026, 11, 27, 9), .medicine, payload: EventPayload(medicine: MedicineDetails(name: "=HYPERLINK(\"x\")")))])
        #expect(column(rows, "Note", row: 1) == note)
        #expect(column(rows, "Details", row: 2) == "'=HYPERLINK(\"x\")")
        #expect(csvCell("+44") == "'+44")
        #expect(csvCell("-1") == "'-1")
        #expect(csvCell("@me") == "'@me")
        #expect(csvCell("plain") == "plain")
        #expect(csvCell("plain", quoted: true) == "\"plain\"")
        #expect(csvCell("\u{FF1D}1+1") == "'\u{FF1D}1+1", "a full-width equals")
        #expect(csvCell("\n=1+1") == "\"'\n=1+1\"", "a line break before it")
        #expect(csvCell("a;b") == "\"a;b\"", "a semicolon, for regions that split on it")
        #expect(csvCell("a\r\nb") == "\"a\r\nb\"", "CRLF, one Swift character, still quoted")
    }
}
