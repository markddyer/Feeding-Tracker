import Foundation
import Testing
@testable import FeedingCore

/// The made-up amount asked at the start of a bottle feed (`docs/planning/21-made-up-at-start.md`,
/// MU1 to MU3): stored on the running feed, kept until Finish, then only "Any left?" is asked.
@Suite("Made-up amount at the start")
struct MadeUpAtStartTests {
    let start = at(2026, 12, 1, 3)
    let zone = "Europe/London"

    func tap(_ action: WatchAction, in data: inout HouseholdData, by member: MemberID = parentA, at time: Date) -> WatchOutcome {
        data.applyWatchAction(WatchActionRequest(action: action, at: time), babyID: baby, by: member, timeZoneID: zone, now: time)
    }

    func request(_ command: WatchCommand, in data: inout HouseholdData, at time: Date) -> WatchOutcome {
        data.applyWatchRequest(WatchRequest(command: command, at: time), babyID: baby, by: parentA, timeZoneID: zone)
    }

    func bottle(_ data: HouseholdData, _ id: String) -> Bottle? {
        data.events[id]?.snapshot.payload?.feed?.bottles.first
    }

    // MARK: The phone

    @Test func aStartWithAnAmountHoldsItWhileTheFeedRuns() {
        var data = HouseholdData()
        let id = data.startFeed(babyID: baby, side: nil, bottle: .formula, madeUp: 120, by: parentA, timeZoneID: zone, now: start)
        #expect(bottle(data, id)?.madeUpML == 120)
        #expect(bottle(data, id)?.ml == nil, "the amount taken comes with what was left, after Finish")
        #expect(data.events[id]?.snapshot.payload?.v == 5)
        #expect(data.feedInProgress(babyID: baby)?.id == id)
        // Kept through an edit while it runs, and through Finish.
        let noted = data.edit(id, by: parentA, now: start.addingTimeInterval(60)) { $0.payload?.note = "sleepy" }
        #expect(noted)
        #expect(bottle(data, id)?.madeUpML == 120)
        let finished = data.finishFeed(id, by: parentA, now: start.addingTimeInterval(1200))
        #expect(finished)
        #expect(bottle(data, id)?.madeUpML == 120)
    }

    @Test func anAmountThatDoesntFitStartsTheBottleWithNone() {
        var data = HouseholdData()
        for ml in [0, -5, 305] {
            let id = data.startFeed(babyID: baby, side: nil, bottle: .expressed, madeUp: ml, by: parentA, timeZoneID: zone,
                                    now: start.addingTimeInterval(Double(ml)))
            #expect(bottle(data, id)?.madeUpML == nil, "\(ml) ml")
            #expect(data.events[id]?.snapshot.payload?.v == 1)
            _ = data.delete(id, by: parentA, now: start.addingTimeInterval(400))
        }
        #expect(BottleAmounts.madeUp(300) == 300)
        #expect(BottleAmounts.madeUp(nil) == nil)
    }

    /// After Finish the panel's one question for the bottle is "Any left?": it still waits for the
    /// amount taken, with its made-up amount known.
    @Test func finishLeavesOnlyWhatWasLeftToAsk() throws {
        var data = HouseholdData()
        let id = data.startFeed(babyID: baby, side: nil, bottle: .formula, madeUp: 150, by: parentA, timeZoneID: zone, now: start)
        _ = data.finishFeed(id, by: parentA, now: start.addingTimeInterval(1200))
        let details = try #require(data.events[id]?.snapshot.payload?.feed)
        let choices = DetailChoices(details, bottleOnly: true)
        #expect(choices.unmeasured.map(\.madeUpML) == [150])
        let bottleID = try #require(choices.unmeasured.first?.id)
        #expect(tap(.amounts(feedID: id, bottleID: bottleID, madeUp: 150, left: 30), in: &data, at: start.addingTimeInterval(1300))
                == .applied)
        #expect(bottle(data, id)?.ml == 120)
        #expect(bottle(data, id)?.leftML == 30)
        #expect(DetailChoices(try #require(data.events[id]?.snapshot.payload?.feed), bottleOnly: true).isComplete)
    }

    /// The counts read the amount taken: a running bottle with only its made-up amount adds nothing.
    @Test func aMadeUpAmountAloneCountsNothing() {
        var data = HouseholdData()
        let id = data.startFeed(babyID: baby, side: nil, bottle: .formula, madeUp: 120, by: parentA, timeZoneID: zone, now: start)
        #expect(data.events[id]?.snapshot.payload?.feed?.ml(of: .formula) == 0)
        #expect(bottle(data, id)?.finished == nil)
    }

    @Test func siriStartsWithTheAmountAndSendsAtOnce() {
        var data = HouseholdData()
        guard case .started(let id, _, let milk) = data.quickStartFeed(babyID: baby, bottle: .formula, madeUp: 90, by: parentA,
                                                                        timeZoneID: zone, now: start) else {
            Issue.record("not started")
            return
        }
        #expect(milk == .formula)
        #expect(bottle(data, id)?.madeUpML == 90)
        #expect(data.events[id]?.uploadNotBefore == nil)
        // Nothing while a feed runs.
        if case .alreadyRunning = data.quickStartFeed(babyID: baby, bottle: .formula, madeUp: 90, by: parentA, timeZoneID: zone,
                                                      now: start.addingTimeInterval(60)) {} else { Issue.record("a second feed") }
        // A breastfeed has no bottle, so no amount.
        var breast = HouseholdData()
        guard case .started(let feed, _, _) = breast.quickStartFeed(babyID: baby, bottle: nil, madeUp: 90, by: parentA,
                                                                     timeZoneID: zone, now: start) else { return }
        #expect(breast.events[feed]?.snapshot.payload?.feed?.bottles.isEmpty == true)
    }

    /// Siri's "Breast", then "Left" (`22-milk-type-at-start.md`, MT2 A): the feed starts on that
    /// side, timed from its start; a bottle named too wins over the side.
    @Test func siriStartsABreastfeedOnItsSide() {
        var data = HouseholdData()
        guard case .started(let id, _, let milk) = data.quickStartFeed(babyID: baby, bottle: nil, madeUp: nil, side: .right,
                                                                        by: parentA, timeZoneID: zone, now: start) else {
            Issue.record("not started")
            return
        }
        #expect(milk == nil)
        let breast = data.events[id]?.snapshot.payload?.feed?.breast ?? []
        #expect(breast.count == 1)
        #expect(breast.first?.side == .right)
        #expect(breast.first?.startedAt == start)
        #expect(breast.first?.durationSeconds == nil, "the side runs")
        #expect(data.events[id]?.uploadNotBefore == nil)

        var both = HouseholdData()
        guard case .started(let feed, _, _) = both.quickStartFeed(babyID: baby, bottle: .formula, madeUp: 120, side: .left,
                                                                   by: parentA, timeZoneID: zone, now: start) else {
            Issue.record("a bottle with a side left over didn't start")
            return
        }
        #expect(both.events[feed]?.snapshot.payload?.feed?.breast.isEmpty == true)
        #expect(bottle(both, feed)?.madeUpML == 120)
    }

    /// A bottle during a breastfeed, with its amount asked first: on the running feed while it has
    /// none, from either parent's phone (`OthersFeed.swift`), as the phone's Bottle button.
    @Test func aBottleDuringAFeedTakesItsAmount() {
        var data = HouseholdData()
        let id = data.startFeed(babyID: baby, side: .left, by: parentA, timeZoneID: zone, now: start)
        let added = data.addRunningBottle(id, milk: .expressed, madeUp: 60, by: parentA, now: start.addingTimeInterval(300))
        #expect(added != nil)
        #expect(bottle(data, id)?.madeUpML == 60)
        #expect(data.addRunningBottle(id, milk: .formula, madeUp: 60, by: parentA, now: start.addingTimeInterval(400)) == nil,
                "one bottle while it runs")
        #expect(data.addRunningBottle(id, milk: .formula, madeUp: 60, by: parentB, now: start.addingTimeInterval(400)) == nil,
                "one bottle while it runs, from either phone")
        let theirs = data.startFeed(babyID: baby, side: .right, by: parentB, timeZoneID: zone, now: start.addingTimeInterval(1800))
        #expect(data.addRunningBottle(theirs, milk: .formula, madeUp: 90, by: parentA, now: start.addingTimeInterval(1900)) != nil,
                "the other parent's running feed takes it")
        #expect(bottle(data, theirs)?.madeUpML == 90)
        _ = data.finishFeed(theirs, by: parentA, now: start.addingTimeInterval(2400))
        let other = data.startFeed(babyID: baby, side: .left, by: parentB, timeZoneID: zone, now: start.addingTimeInterval(3600))
        _ = data.finishFeed(other, by: parentB, now: start.addingTimeInterval(4000))
        #expect(data.addRunningBottle(other, milk: .formula, madeUp: 60, by: parentB, now: start.addingTimeInterval(4100)) == nil,
                "not on a finished feed")
    }

    // MARK: The watch

    @Test func theWatchsStartCarriesTheAmount() {
        var data = HouseholdData()
        #expect(request(.start(feedID: "f1", bottle: .formula, bottleID: "b1", madeUp: 150), in: &data, at: start) == .applied)
        #expect(bottle(data, "f1")?.madeUpML == 150)
        #expect(bottle(data, "f1")?.id == "b1")
        // Sent twice: nothing more.
        #expect(request(.start(feedID: "f1", bottle: .formula, bottleID: "b1", madeUp: 150), in: &data, at: start) == .unchanged)
        // An amount that doesn't fit, or a start with none (an older watch): no amount.
        var other = HouseholdData()
        _ = request(.start(feedID: "f2", bottle: .formula, bottleID: "b2", madeUp: 400), in: &other, at: start)
        #expect(bottle(other, "f2")?.madeUpML == nil)
        var older = HouseholdData()
        _ = request(.start(feedID: "f3", bottle: .formula, bottleID: "b3"), in: &older, at: start)
        #expect(bottle(older, "f3")?.madeUpML == nil)
    }

    @Test func theWatchsBottleDuringAFeedCarriesTheAmountOnlyWhileItRuns() {
        var data = HouseholdData()
        let id = data.startFeed(babyID: baby, side: .left, by: parentA, timeZoneID: zone, now: start)
        #expect(tap(.addBottle(feedID: id, bottleID: "b1", milk: .formula, ml: nil, madeUp: 90), in: &data,
                    at: start.addingTimeInterval(300)) == .applied)
        #expect(bottle(data, id)?.madeUpML == 90)
        // After Finish, "Add to this feed" sends the two amounts together (`amounts`), never a
        // made-up amount alone.
        let past = data.startFeed(babyID: baby, side: .left, by: parentA, timeZoneID: zone, now: start.addingTimeInterval(7200))
        _ = data.finishFeed(past, by: parentA, now: start.addingTimeInterval(8000))
        #expect(tap(.addBottle(feedID: past, bottleID: "b2", milk: .formula, ml: nil, madeUp: 90), in: &data,
                    at: start.addingTimeInterval(8100)) == .applied)
        #expect(bottle(data, past)?.madeUpML == nil)
    }

    @Test func theWatchShowsTheAmountAtOnce() {
        var state = WatchState(madeAt: start, setUp: true, bottleOnly: true)
        state = state.applying(WatchRequest(command: .start(feedID: "f1", bottle: .formula, bottleID: "b1", madeUp: 120), at: start))
        #expect(state.running?.bottles.first?.madeUpML == 120)
    }

    /// The wheel before a start waits 10 minutes, as the watch face's milk question: a Start tapped
    /// later starts nothing, so a feed is never logged long after it began (outside review, 2).
    @Test func theWheelWaitsTenMinutes() {
        #expect(StartAmountQuestion.isOpen(openedAt: start, now: start))
        #expect(StartAmountQuestion.isOpen(openedAt: start, now: start.addingTimeInterval(9 * 60 + 59)))
        #expect(!StartAmountQuestion.isOpen(openedAt: start, now: start.addingTimeInterval(10 * 60)))
        #expect(!StartAmountQuestion.isOpen(openedAt: start, now: start.addingTimeInterval(-3600)), "a clock set back")
    }

    /// A newer phone reads an older watch's start and bottle, which have no `madeUp`.
    @Test func anOlderWatchsTapsHaveNoAmount() throws {
        let start = Data(#"{"start":{"feedID":"f1","bottle":"formula","bottleID":"b1"}}"#.utf8)
        guard case .start(let feedID, let milk, _, let doneBy, let madeUp, let side) = try JSONDecoder().decode(WatchCommand.self, from: start)
        else { Issue.record("unread"); return }
        #expect(feedID == "f1" && milk == .formula && doneBy == nil && madeUp == nil && side == nil)
        let add = Data(#"{"addBottle":{"feedID":"f1","bottleID":"b1","milk":"expressed"}}"#.utf8)
        guard case .addBottle(_, let bottleID, _, let ml, let made) = try JSONDecoder().decode(WatchAction.self, from: add)
        else { Issue.record("unread"); return }
        #expect(bottleID == "b1" && ml == nil && made == nil)
    }

    @Test func thePhoneListsItAndAnOlderPhoneStillReadsTheTaps() throws {
        #expect(WatchCapability.all.contains(WatchCapability.madeUpAtStart))
        // An older phone's start and bottle have no `madeUp`: it reads the newer taps without it.
        enum OlderCommand: Codable {
            case start(feedID: String, bottle: MilkKind?, bottleID: String, doneBy: MemberID?)
        }
        enum OlderAction: Codable {
            case addBottle(feedID: String, bottleID: String, milk: MilkKind, ml: Int?)
        }
        let start = try JSONEncoder().encode(WatchCommand.start(feedID: "f1", bottle: .formula, bottleID: "b1", madeUp: 120))
        guard case .start(let feedID, let milk, _, _) = try JSONDecoder().decode(OlderCommand.self, from: start) else {
            Issue.record("unread")
            return
        }
        #expect(feedID == "f1" && milk == .formula)
        let add = try JSONEncoder().encode(WatchAction.addBottle(feedID: "f1", bottleID: "b1", milk: .expressed, ml: nil, madeUp: 60))
        guard case .addBottle(_, let bottleID, _, _) = try JSONDecoder().decode(OlderAction.self, from: add) else {
            Issue.record("unread")
            return
        }
        #expect(bottleID == "b1")
    }
}
