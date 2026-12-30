import Foundation
import Testing
@testable import FeedingCore

/// Live pumping (`docs/planning/20-live-pumping.md`): start, side, finish and discard, on the
/// phone and from the watch, and a running pump left out of the counts.
@Suite("Live pumping")
struct PumpingTests {
    let now = at(2026, 11, 30, 11, 0)
    let zone = "Europe/London"

    func household() -> HouseholdData {
        var data = HouseholdData()
        data.put(PlainRecord(type: .baby, name: baby, modifiedAt: now,
                             payload: try? PayloadCoder.encode(BabyPayload(name: "Baby", birthDate: date("2026-11-04")))))
        return data
    }

    @Test func aPumpStartsNowOnItsSideAndRunsUntilFinished() throws {
        var data = household()
        let id = data.startPump(babyID: baby, side: .both, by: parentB, timeZoneID: zone, now: now)
        let running = data.pumpsInProgress(babyID: baby, now: now.addingTimeInterval(600))
        #expect(running.map(\.id) == [id])
        #expect(running.first?.event.startedAt == now)
        #expect(running.first?.event.endedAt == nil)
        #expect(running.first?.payload?.pump == PumpDetails(side: .both))
        #expect(running.first?.event.loggedBy == parentB)

        let ok1 = data.setPumpSide(id, to: .left, by: parentB, now: now.addingTimeInterval(60))
        #expect(ok1)
        #expect(data.events[id]?.snapshot.payload?.pump?.side == .left)

        let end = now.addingTimeInterval(20 * 60)
        let ok2 = data.finishPump(id, leftML: 70, rightML: nil, by: parentB, now: end)
        #expect(ok2)
        let pump = try #require(data.events[id]?.snapshot)
        #expect(pump.event.endedAt == end)
        #expect(pump.payload?.pump == PumpDetails(side: .left, leftML: 70, rightML: nil))
        #expect(data.pumpsInProgress(babyID: baby, now: end).isEmpty)
        // A second Finish, or a side change afterwards, changes nothing.
        let ok3 = data.finishPump(id, leftML: 10, rightML: nil, by: parentA, now: end.addingTimeInterval(60))
        #expect(!ok3)
        let ok4 = data.setPumpSide(id, to: .right, by: parentB, now: end.addingTimeInterval(60))
        #expect(!ok4)
        #expect(data.events[id]?.snapshot.payload?.pump?.leftML == 70)
    }

    /// "Later": finished with no amounts, to add them when editing (PU2).
    @Test func laterFinishesWithNoAmounts() {
        var data = household()
        let id = data.startPump(babyID: baby, side: .right, by: parentB, timeZoneID: zone, now: now)
        let ok5 = data.finishPump(id, leftML: nil, rightML: nil, by: parentB, now: now.addingTimeInterval(900))
        #expect(ok5)
        #expect(data.events[id]?.snapshot.payload?.pump == PumpDetails(side: .right))
        #expect(data.events[id]?.event.endedAt == now.addingTimeInterval(900))
    }

    @Test func amountsStayInTheWheelsRange() {
        var data = household()
        let id = data.startPump(babyID: baby, side: .both, by: parentB, timeZoneID: zone, now: now)
        let ok6 = data.finishPump(id, leftML: 900, rightML: -5, by: parentB, now: now.addingTimeInterval(900))
        #expect(ok6)
        #expect(data.events[id]?.snapshot.payload?.pump == PumpDetails(side: .both, leftML: 300, rightML: nil))
    }

    /// Stop · discard removes it; a clock set back never ends a pump before its start.
    @Test func discardRemovesAndAnEndNeverComesBeforeTheStart() {
        var data = household()
        let id = data.startPump(babyID: baby, side: .left, by: parentB, timeZoneID: zone, now: now)
        let ok7 = data.delete(id, by: parentB, now: now.addingTimeInterval(60))
        #expect(ok7)
        #expect(data.pumpsInProgress(babyID: baby, now: now).isEmpty)
        let other = data.startPump(babyID: baby, side: .left, by: parentB, timeZoneID: zone, now: now)
        let ok8 = data.finishPump(other, leftML: 50, rightML: nil, by: parentB, now: now.addingTimeInterval(-600))
        #expect(ok8)
        #expect(data.events[other]?.event.endedAt == now)
    }

    /// An old pump saved with "Finished" off never shows as running, and still counts.
    @Test func anOldPumpWithNoEndIsNotRunning() {
        var data = household()
        data.add(kind: .pump, babyID: baby, startedAt: now.addingTimeInterval(-13 * 3600),
                 payload: EventPayload(pump: PumpDetails(side: .both, leftML: 40, rightML: 40)), by: parentB,
                 timeZoneID: zone, now: now.addingTimeInterval(-13 * 3600))
        #expect(data.pumpsInProgress(babyID: baby, now: now).isEmpty)
        let summary = summarise(data.snapshots, babyID: baby, from: now.addingTimeInterval(-24 * 3600), to: now)
        #expect(summary.pumpSessions == 1)
        #expect(summary.pumpedML == 80)
    }

    /// A running pump has no amount yet: it is left out of the counts until it is finished.
    @Test func aRunningPumpIsCountedOnceFinished() {
        var data = household()
        let id = data.startPump(babyID: baby, side: .both, by: parentB, timeZoneID: zone, now: now)
        let later = now.addingTimeInterval(10 * 60)
        #expect(summarise(data.snapshots, babyID: baby, from: now.addingTimeInterval(-3600), to: later).pumpSessions == 0)
        let today = graphDays(data.snapshots, babyID: baby, timeZone: london, range: .week, now: later)
        #expect(today.allSatisfy { $0.pumpSessions == 0 })
        data.finishPump(id, leftML: 60, rightML: 50, by: parentB, now: later)
        let summary = summarise(data.snapshots, babyID: baby, from: now.addingTimeInterval(-3600), to: later)
        #expect(summary.pumpSessions == 1)
        #expect(summary.pumpedML == 110)
        #expect(graphDays(data.snapshots, babyID: baby, timeZone: london, range: .week, now: later).last?.pumpedML == 110)
    }

    /// A running pump never changes the alerts: they come from feeds only.
    @Test func aRunningPumpNeverMovesTheAlerts() {
        var data = household()
        data.add(kind: .feed, babyID: baby, startedAt: now.addingTimeInterval(-3600), endedAt: now.addingTimeInterval(-3000),
                 payload: EventPayload(feed: FeedDetails()), by: parentA, timeZoneID: zone, now: now.addingTimeInterval(-3600))
        let before = run(data.allEvents, now: now)
        data.startPump(babyID: baby, side: .both, by: parentB, timeZoneID: zone, now: now)
        #expect(run(data.allEvents, now: now) == before)
    }

    @Test func theWheelsStartAtTheLastPumpsAmounts() {
        var data = household()
        #expect(data.lastPumpAmounts(babyID: baby) == (nil, nil))
        let first = data.startPump(babyID: baby, side: .both, by: parentB, timeZoneID: zone, now: now)
        data.finishPump(first, leftML: 60, rightML: 45, by: parentB, now: now.addingTimeInterval(900))
        let second = data.startPump(babyID: baby, side: .left, by: parentB, timeZoneID: zone, now: now.addingTimeInterval(3600))
        data.finishPump(second, leftML: nil, rightML: nil, by: parentB, now: now.addingTimeInterval(4500))
        // The one with no amounts is passed over.
        #expect(data.lastPumpAmounts(babyID: baby) == (60, 45))
    }

    // MARK: From the watch

    func apply(_ data: inout HouseholdData, _ action: WatchAction, at time: Date? = nil, by me: MemberID = parentB) -> WatchOutcome {
        data.applyWatchAction(WatchActionRequest(action: action, at: time ?? now), babyID: baby, by: me, timeZoneID: zone,
                              now: time ?? now)
    }

    @Test func theWatchStartsChangesAndFinishesAPump() {
        var data = household()
        #expect(apply(&data, .startPump(id: "p1", side: .both)) == .applied)
        #expect(apply(&data, .startPump(id: "p1", side: .both)) == .unchanged)
        #expect(data.events["p1"]?.event.startedAt == now)
        #expect(data.events["p1"]?.uploadNotBefore == nil)
        #expect(apply(&data, .pumpSide(id: "p1", side: .right), at: now.addingTimeInterval(60)) == .applied)
        #expect(apply(&data, .pumpSide(id: "p1", side: .right), at: now.addingTimeInterval(60)) == .unchanged)
        let end = now.addingTimeInterval(1200)
        #expect(apply(&data, .finishPump(id: "p1", leftML: nil, rightML: 80), at: end) == .applied)
        #expect(data.events["p1"]?.snapshot.payload?.pump == PumpDetails(side: .right, rightML: 80))
        #expect(data.events["p1"]?.event.endedAt == end)
        // The same Finish again changes nothing; a different one after it is turned down.
        #expect(apply(&data, .finishPump(id: "p1", leftML: nil, rightML: 80), at: end) == .unchanged)
        #expect(apply(&data, .finishPump(id: "p1", leftML: nil, rightML: 20), at: end) == .refused)
        // A finished pump isn't discarded from the watch.
        #expect(apply(&data, .discardPump(id: "p1"), at: end) == .refused)
    }

    /// A side, Finish or discard that names its start tap waits for it; one about a pump that is
    /// gone (removed outright on the phone) is turned down, so the watch never waits for ever.
    @Test func aTapBeforeItsStartWaitsAndOneForAGonePumpIsTurnedDown() {
        var data = household()
        func send(_ action: WatchAction, after: String?) -> WatchOutcome {
            data.applyWatchAction(WatchActionRequest(action: action, at: now, after: after), babyID: baby, by: parentB,
                                  timeZoneID: zone, now: now)
        }
        #expect(send(.pumpSide(id: "p9", side: .left), after: "start-tap") == .waiting)
        #expect(send(.finishPump(id: "p9", leftML: nil, rightML: nil), after: "start-tap") == .waiting)
        #expect(send(.discardPump(id: "p9"), after: "start-tap") == .waiting)
        #expect(send(.pumpSide(id: "p9", side: .left), after: nil) == .refused)
        #expect(send(.finishPump(id: "p9", leftML: nil, rightML: nil), after: nil) == .refused)
        #expect(send(.discardPump(id: "p9"), after: nil) == .refused)
    }

    // MARK: Two phones

    /// A side change made on one phone while the pump ran never wipes the amounts the other
    /// phone's Finish gave, whichever stamp is later, and either way round.
    @Test func aSideChangeNeverWipesAFinishsAmounts() throws {
        var base = household()
        let id = base.startPump(babyID: baby, side: .both, by: parentB, timeZoneID: zone, now: now)
        var finishedOnB = base
        finishedOnB.finishPump(id, leftML: 50, rightML: 40, by: parentB, now: now.addingTimeInterval(600))
        var changedOnA = base
        changedOnA.setPumpSide(id, to: .left, by: parentA, now: now.addingTimeInterval(605))
        let finished = try #require(finishedOnB.events[id]?.snapshot)
        let changed = try #require(changedOnA.events[id]?.snapshot)
        // Phone A's later side change meets iCloud's finished copy.
        let onA = merge(local: changed, server: finished, changedLocally: [.pump])
        #expect(onA.snapshot.event.endedAt == now.addingTimeInterval(600))
        #expect(onA.snapshot.payload?.pump == PumpDetails(side: .both, leftML: 50, rightML: 40))
        // Phone B's Finish meets iCloud's copy that already has A's later side change.
        let onB = merge(local: finished, server: changed, changedLocally: [.endedAt, .pump])
        #expect(onB.snapshot.event.endedAt == now.addingTimeInterval(600))
        #expect(onB.snapshot.payload?.pump == PumpDetails(side: .both, leftML: 50, rightML: 40))
        // Two Finishes with amounts: the later one wins, and a side it left out keeps the other's
        // (30 Dec 2026).
        var finishedOnA = base
        finishedOnA.finishPump(id, leftML: 70, rightML: nil, by: parentA, now: now.addingTimeInterval(700))
        let later = try #require(finishedOnA.events[id]?.snapshot)
        let both = merge(local: later, server: finished, changedLocally: [.endedAt, .pump])
        #expect(both.snapshot.payload?.pump == PumpDetails(side: .both, leftML: 70, rightML: 40))
    }

    // MARK: Who is pumping

    /// The card names, and the watch counts as theirs, the parent who breastfeeds, as "Who did
    /// what" does; with no answer, whoever started it.
    @Test func thePumperIsTheParentWhoBreastfeeds() {
        var data = household()
        let id = data.startPump(babyID: baby, side: .both, by: parentA, timeZoneID: zone, now: now)
        let pump = data.events[id]!.snapshot
        #expect(data.pumper(pump) == parentA)
        data.setBreastfeeder(.member(parentB), now: now)
        #expect(data.pumper(pump) == parentB)
        let state = data.watchState(me: parentB, names: [parentA: "Alex", parentB: "Sam"], colours: [:], bottleOnly: false,
                                    lookSetting: .automatic, now: now.addingTimeInterval(60))
        #expect(state.pumps?.first?.mine == true)
    }

    /// The whole-log spreadsheet says a pump is still running.
    @Test func theSpreadsheetSaysAPumpIsRunning() {
        var data = household()
        data.startPump(babyID: baby, side: .left, by: parentB, timeZoneID: zone, now: now)
        let text = logExportCSV(data.snapshots, babyID: baby, timeZone: london, names: [parentB: "Sam"], doneBy: { _ in nil })
        #expect(text.contains("Left, still running"))
    }

    @Test func theWatchDiscardsARunningPump() {
        var data = household()
        _ = apply(&data, .startPump(id: "p1", side: .left))
        #expect(apply(&data, .discardPump(id: "p1"), at: now.addingTimeInterval(120)) == .applied)
        #expect(data.pumpsInProgress(babyID: baby, now: now).isEmpty)
        #expect(apply(&data, .discardPump(id: "p1"), at: now.addingTimeInterval(120)) == .unchanged)
    }

    @Test func theNewTapsNeedThePhoneToUnderstandRunningPumps() {
        for action: WatchAction in [.startPump(id: "p", side: .both), .pumpSide(id: "p", side: .left),
                                    .finishPump(id: "p", leftML: nil, rightML: nil), .discardPump(id: "p")] {
            #expect(WatchActionRequest(action: action, at: now).capability == WatchCapability.runningPump)
            #expect(WatchActionRequest(action: action, at: now).entryID == "p")
        }
        #expect(WatchCapability.all.contains(WatchCapability.runningPump))
    }

    /// The phone tells the watch which pumps run, who started them, and where the wheels start; the
    /// watch shows its own taps at once.
    @Test func theWatchSeesRunningPumps() {
        var data = household()
        let finished = data.startPump(babyID: baby, side: .both, by: parentB, timeZoneID: zone, now: now.addingTimeInterval(-7200))
        data.finishPump(finished, leftML: 55, rightML: 65, by: parentB, now: now.addingTimeInterval(-6600))
        let id = data.startPump(babyID: baby, side: .left, by: parentB, timeZoneID: zone, now: now)
        let state = data.watchState(me: parentA, names: [parentA: "Alex", parentB: "Sam"], colours: [parentA: "teal", parentB: "plum"],
                                    bottleOnly: false, lookSetting: .automatic, now: now.addingTimeInterval(60))
        #expect(state.pumps == [WatchPump(id: id, startedAt: now, side: .left, mine: false, byName: "Sam", byColour: "plum")])
        #expect(state.lastPumpLeftML == 55)
        #expect(state.lastPumpRightML == 65)

        var mine = state
        mine.pumps = []
        mine.myColour = "teal"
        let started = mine.applying(WatchActionRequest(action: .startPump(id: "w1", side: .both), at: now))
        #expect(started.pumps?.map(\.id) == ["w1"])
        #expect(started.pumps?.first?.mine == true)
        let changed = started.applying(WatchActionRequest(action: .pumpSide(id: "w1", side: .right), at: now))
        #expect(changed.pumps?.first?.side == .right)
        let done = changed.applying(WatchActionRequest(action: .finishPump(id: "w1", leftML: nil, rightML: 40), at: now))
        #expect(done.pumps?.isEmpty == true)
    }
}
