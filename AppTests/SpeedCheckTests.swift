import FeedingCore
import Foundation
import Testing
@testable import FeedingDev

/// How long Home's facts and a saved change take with a long made-up log (`24-faster-screens.md`).
/// A report to read, not a gate: it runs only when asked, and prints `SPEED` lines. Run it with
/// `TEST_RUNNER_SPEED_CHECK=1` and `-only-testing:FeedingAppTests/SpeedCheckTests`, in the
/// simulator or on a phone. The made-up log has about 27 entries a day: 10 feeds, 8 nappies,
/// 5 sleeps, 3 pumps and a medicine, from two parents.
@Suite("Speed check", .enabled(if: ProcessInfo.processInfo.environment["SPEED_CHECK"] != nil))
@MainActor
struct SpeedCheckTests {
    let parentA: MemberID = "parent-a"
    let parentB: MemberID = "parent-b"
    let baby = "baby-1"
    let zone = "Europe/London"

    func household(days: Int, now: Date) -> HouseholdData {
        var data = HouseholdData()
        for day in 0..<days {
            let base = now.addingTimeInterval(-Double(day) * 86400)
            for i in 0..<10 {
                let start = base.addingTimeInterval(-Double(i) * 8640 - 600)
                let details = i % 3 == 0
                    ? FeedDetails(bottles: [Bottle(milk: .formula, ml: 90, madeUpML: 120)])
                    : FeedDetails(breast: [BreastSegment(side: .left, durationSeconds: 600),
                                           BreastSegment(side: .right, durationSeconds: 480)])
                data.add(kind: .feed, babyID: baby, startedAt: start, endedAt: start.addingTimeInterval(1500),
                         payload: EventPayload(feed: details), by: i % 2 == 0 ? parentA : parentB, timeZoneID: zone, now: start)
            }
            for i in 0..<8 {
                let at = base.addingTimeInterval(-Double(i) * 10800 - 1200)
                data.add(kind: .nappy, babyID: baby, startedAt: at, payload: EventPayload(nappy: NappyDetails(wee: true, poo: i % 2 == 0)),
                         by: i % 2 == 0 ? parentA : parentB, timeZoneID: zone, now: at)
            }
            for i in 0..<5 {
                let at = base.addingTimeInterval(-Double(i) * 17280 - 2400)
                data.add(kind: .sleep, babyID: baby, startedAt: at, endedAt: at.addingTimeInterval(5400), payload: EventPayload(),
                         by: i % 2 == 0 ? parentA : parentB, timeZoneID: zone, now: at)
            }
            for i in 0..<3 {
                let at = base.addingTimeInterval(-Double(i) * 28800 - 3000)
                data.add(kind: .pump, babyID: baby, startedAt: at, endedAt: at.addingTimeInterval(1200),
                         payload: EventPayload(pump: PumpDetails(side: .both, leftML: 40, rightML: 50)), by: parentA,
                         timeZoneID: zone, now: at)
            }
            let at = base.addingTimeInterval(-36000)
            data.add(kind: .medicine, babyID: baby, startedAt: at, payload: EventPayload(medicine: MedicineDetails(name: "Vitamin D")),
                     by: parentB, timeZoneID: zone, now: at)
        }
        return data
    }

    /// The average of `runs` runs, in milliseconds, after one run to warm up.
    func time(_ runs: Int = 10, _ body: () -> Void) -> Double {
        body()
        let took = ContinuousClock().measure { for _ in 0..<runs { body() } }
        return (Double(took.components.seconds) * 1000 + Double(took.components.attoseconds) / 1e15) / Double(runs)
    }

    func report(_ label: String, _ ms: Double) {
        print("SPEED \(label): \(String(format: "%.1f", ms)) ms")
    }

    @Test(arguments: [28, 56])
    func homeAndASavedChange(days: Int) throws {
        let now = Date()
        let data = household(days: days, now: now)
        print("SPEED \(days) days, \(data.events.count) entries")
        report("Home's facts", time {
            let facts = HomeFacts(data: data, babyID: baby, me: parentA, names: [parentA: "A", parentB: "B"], now: now)
            _ = facts.totals
        })
        report("who did what", time { _ = data.whoDidIt(babyID: baby, now: now) })
        report("what the screens show", time { _ = data.visibleSnapshots(babyID: baby) })

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("speed-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("household.json")
        try HouseholdFile.save(data, to: file)
        let store = HouseholdStore(fileURL: file, alarmsSet: { false })
        var minute = 0.0
        func logNappy() {
            minute += 1
            let at = now.addingTimeInterval(minute * 60)
            store.change {
                $0.add(kind: .nappy, babyID: baby, startedAt: at, payload: EventPayload(nappy: NappyDetails(wee: true, poo: false)),
                       by: parentA, timeZoneID: zone, now: at)
            }
        }
        func homeFacts() -> HomeFacts {
            HomeFacts(data: store.data, babyID: baby, me: parentA, names: [parentA: "A", parentB: "B"], now: now,
                      shown: store.visible(babyID: baby))
        }
        // What the screen waits for: the tap, then Home's facts after it, as Home works them out.
        report("a nappy logged (the tap, with the save)", time {
            logNappy()
            store.waitForSaves()
        })
        report("a nappy logged, then Home's facts", time {
            logNappy()
            _ = homeFacts().totals
        })
        store.waitForSaves()
        report("Home's facts with no change (every 20 seconds)", time { _ = homeFacts().totals })
    }
}
