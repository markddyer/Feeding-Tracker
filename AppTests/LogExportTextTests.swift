import FeedingCore
import Foundation
import Testing
@testable import FeedingDev

/// The whole log's file (`docs/planning/17-whole-log-export.md`).
@Suite("The whole log as a spreadsheet: the file")
struct LogExportTextTests {
    let london = TimeZone(identifier: "Europe/London")!

    @Test func theFileIsNamedForTheBabyAndToday() {
        let day = PlainDate("2026-11-28")!
        let name = LogExportText.fileName(name: "Baby", today: day, zone: london)
        #expect(name.hasPrefix("Baby, whole log to 28 "))
        #expect(name.hasSuffix(" 2026.csv"))
        #expect(LogExportText.fileName(name: "", today: day, zone: london).hasPrefix("Little Log, "))
        let long = LogExportText.fileName(name: String(repeating: "A", count: 90), today: day, zone: london)
        #expect(long.hasSuffix(" 2026.csv"), "a long name never cuts the date off")
    }

    /// The real file: the byte order mark, then the lines; a feed logged on both phones is one
    /// line, as History shows it (Codex review, test gaps).
    @Test func theFileHoldsEachEntryOnceAfterAByteOrderMark() throws {
        var data = HouseholdData()
        let start = Date(timeIntervalSince1970: 1_795_000_000)
        let feed = EventPayload(feed: FeedDetails(bottles: [Bottle(milk: .formula, ml: 120)]))
        data.add(kind: .feed, babyID: "b", startedAt: start, endedAt: start.addingTimeInterval(1200), payload: feed,
                 by: "parent-a", timeZoneID: "Europe/London", now: start)
        data.add(kind: .feed, babyID: "b", startedAt: start.addingTimeInterval(60), endedAt: start.addingTimeInterval(1260),
                 payload: feed, by: "parent-b", timeZoneID: "Europe/London", now: start.addingTimeInterval(60))
        let request = LogExportRequest(data: data, babyID: "b", babyName: "Baby",
                                       names: ["parent-a": "Sam", "parent-b": "Alex"], at: start.addingTimeInterval(7200))
        let csv = request.csv()
        #expect(csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }.count == 2, "the header and one feed: \(csv)")
        #expect(csv.contains("\"Sam\""))

        let file = try LogExportFile.write(csv: csv, named: request.fileName)
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        #expect(file.lastPathComponent == request.fileName)
        let bytes = try Data(contentsOf: file)
        #expect(Array(bytes.prefix(3)) == [0xEF, 0xBB, 0xBF], "the UTF-8 byte order mark")
        #expect(String(decoding: bytes.dropFirst(3), as: UTF8.self) == csv)
    }
}
