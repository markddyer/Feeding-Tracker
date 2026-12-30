import Foundation
import Testing
@testable import FeedingCore

/// A pump's amounts, and the pump itself, are never lost (30 Dec 2026, `docs/planning/20-live-pumping.md`,
/// "Amounts that disappeared"): each test is one way a parent's entry was dropped without a word.
@Suite("A pump keeps its amounts")
struct PumpAmountsKeptTests {
    let now = at(2026, 12, 30, 11, 0)
    let zone = "Europe/London"

    func running(_ side: PumpSide = .both) -> HouseholdData {
        var data = HouseholdData()
        data.startPump(id: "pump", babyID: baby, side: side, by: parentB, timeZoneID: zone, now: now)
        return data
    }

    func details(_ data: HouseholdData) -> PumpDetails? { data.events["pump"]?.snapshot.payload?.pump }

    func watch(_ data: inout HouseholdData, _ action: WatchAction, at time: Date) -> WatchOutcome {
        data.applyWatchAction(WatchActionRequest(action: action, at: time), babyID: baby, by: parentB, timeZoneID: zone, now: time)
    }

    /// The copy iCloud holds once this phone has sent it.
    func sent(_ data: inout HouseholdData, tag: UInt8) throws -> Event {
        let stored = try #require(data.events["pump"])
        data.didUploadEvent("pump", sentRevision: stored.localRevision, systemFields: Data([tag]), serverCreatedAt: now)
        return try #require(data.events["pump"]).event
    }

    // MARK: Finish on a pump that already has amounts

    /// The amounts were typed in the form while the pump still ran. "Later" on its card, or a Save
    /// with the wheels at "Not set" on the other phone, took them away.
    @Test func finishingWithNoAmountsKeepsTheOnesTypedInTheForm() {
        var data = running()
        data.edit("pump", by: parentB, now: now.addingTimeInterval(1200)) {
            $0.payload?.pump = PumpDetails(side: .both, leftML: 60, rightML: 50)
        }
        let finished = data.finishPump("pump", leftML: nil, rightML: nil, by: parentA, now: now.addingTimeInterval(3600))
        #expect(finished)
        #expect(details(data) == PumpDetails(side: .both, leftML: 60, rightML: 50))
    }

    @Test func finishingWithOneAmountKeepsTheOtherSides() {
        var data = running()
        data.edit("pump", by: parentB, now: now.addingTimeInterval(1200)) { $0.payload?.pump?.rightML = 50 }
        let finished = data.finishPump("pump", leftML: 70, rightML: nil, by: parentB, now: now.addingTimeInterval(1300))
        #expect(finished)
        #expect(details(data) == PumpDetails(side: .both, leftML: 70, rightML: 50))
    }

    // MARK: Amounts that come after the pump has ended

    /// "Later" on the iPhone (or a Finish on the other phone), then the amounts on the watch.
    @Test func theWatchsAmountsAreKeptWhenThePumpHasAlreadyEnded() {
        var data = running()
        let end = now.addingTimeInterval(1200)
        data.finishPump("pump", leftML: nil, rightML: nil, by: parentA, now: end)
        let outcome = watch(&data, .finishPump(id: "pump", leftML: 60, rightML: 50), at: end.addingTimeInterval(20))
        #expect(outcome == .applied)
        #expect(details(data) == PumpDetails(side: .both, leftML: 60, rightML: 50))
        #expect(data.events["pump"]?.event.endedAt == end, "it ended when it was finished first")
        // Sent at once, and the same tap again changes nothing.
        #expect(data.eventsToUpload(now: end.addingTimeInterval(20)).map(\.event.id) == ["pump"])
        #expect(watch(&data, .finishPump(id: "pump", leftML: 60, rightML: 50), at: end.addingTimeInterval(20)) == .unchanged)
    }

    /// Amounts already there are never replaced by a late Finish: the watch says "Not saved".
    @Test func aLateFinishNeverReplacesAmounts() {
        var data = running()
        let end = now.addingTimeInterval(1200)
        data.finishPump("pump", leftML: 60, rightML: 50, by: parentB, now: end)
        #expect(watch(&data, .finishPump(id: "pump", leftML: 10, rightML: 10), at: end.addingTimeInterval(20)) == .refused)
        #expect(watch(&data, .finishPump(id: "pump", leftML: nil, rightML: nil), at: end.addingTimeInterval(20)) == .unchanged)
        #expect(details(data) == PumpDetails(side: .both, leftML: 60, rightML: 50))
        // Only a missing side is filled.
        var half = running()
        half.finishPump("pump", leftML: 60, rightML: nil, by: parentB, now: end)
        #expect(watch(&half, .finishPump(id: "pump", leftML: 60, rightML: 50), at: end.addingTimeInterval(20)) == .applied)
        #expect(details(half) == PumpDetails(side: .both, leftML: 60, rightML: 50))
    }

    /// A late Finish that differs on one side still gives the side that had none (Codex's review).
    @Test func aLateFinishStillGivesTheSideThatHadNone() {
        var data = running()
        let end = now.addingTimeInterval(1200)
        data.finishPump("pump", leftML: 60, rightML: nil, by: parentA, now: end)
        #expect(watch(&data, .finishPump(id: "pump", leftML: 70, rightML: 50), at: end.addingTimeInterval(20)) == .applied)
        #expect(details(data) == PumpDetails(side: .both, leftML: 60, rightML: 50))
        #expect(data.events["pump"]?.event.endedAt == end)
    }

    /// The side was changed on the iPhone while the watch, out of reach, asked for both amounts.
    @Test func theWatchsSecondAmountIsKeptWhenTheSideChanged() {
        var data = running()
        data.setPumpSide("pump", to: .left, by: parentB, now: now.addingTimeInterval(600))
        let outcome = watch(&data, .finishPump(id: "pump", leftML: 60, rightML: 50), at: now.addingTimeInterval(1200))
        #expect(outcome == .applied)
        #expect(details(data) == PumpDetails(side: .both, leftML: 60, rightML: 50))
    }

    // MARK: The form, open while the pump finishes elsewhere

    /// The form was opened while the pump ran; then the watch finished it with amounts. Saving a
    /// new side from the form wiped them.
    @Test func theFormKeepsAmountsThatCameWhileItWasOpen() {
        let opened = PumpDetails(side: .both)
        let finished = PumpDetails(side: .both, leftML: 60, rightML: 50)
        #expect(PumpDetails.afterEdit(original: opened, draft: opened, current: finished) == finished)
        // Its own amount wins for its side only.
        #expect(PumpDetails.afterEdit(original: opened, draft: PumpDetails(side: .both, leftML: 70), current: finished)
                == PumpDetails(side: .both, leftML: 70, rightML: 50))
        // A side it moved to Left has no right amount, and one taken off in the form goes.
        #expect(PumpDetails.afterEdit(original: finished, draft: PumpDetails(side: .left, leftML: 60), current: finished)
                == PumpDetails(side: .left, leftML: 60))
        #expect(PumpDetails.afterEdit(original: finished, draft: PumpDetails(side: .both, leftML: 60), current: finished)
                == PumpDetails(side: .both, leftML: 60))
    }

    /// The form is moved to Left, or given a right amount, on details that changed meanwhile: with an
    /// amount on each side the pump is on both, so none is hidden (Codex's review).
    @Test func theFormNeverHidesAnAmount() {
        let opened = PumpDetails(side: .both)
        #expect(PumpDetails.afterEdit(original: opened, draft: PumpDetails(side: .left, leftML: 60),
                                      current: PumpDetails(side: .both, rightML: 50))
                == PumpDetails(side: .both, leftML: 60, rightML: 50))
        #expect(PumpDetails.afterEdit(original: opened, draft: PumpDetails(side: .both, rightML: 50),
                                      current: PumpDetails(side: .left))
                == PumpDetails(side: .both, rightML: 50))
    }

    // MARK: Finish on both phones, and its Undo

    /// Each phone finished it before hearing of the other, each with one side's amount.
    @Test func twoFinishesKeepBothSides() throws {
        var mine = running()
        var other = HouseholdData()
        other.receiveEvent(try sent(&mine, tag: 1), systemFields: Data([1]))
        mine.finishPump("pump", leftML: 60, rightML: nil, by: parentB, now: now.addingTimeInterval(1200))
        other.finishPump("pump", leftML: nil, rightML: 50, by: parentA, now: now.addingTimeInterval(1260))
        // Either order: the first to reach iCloud is what the second meets.
        var (mineSecond, otherFirst) = (mine, other)
        other.receiveEvent(try sent(&mine, tag: 2), systemFields: Data([2]))
        #expect(details(other) == PumpDetails(side: .both, leftML: 60, rightML: 50))
        #expect(other.eventsToUpload(now: now.addingTimeInterval(1300)).map(\.event.id) == ["pump"])
        mineSecond.receiveEvent(try sent(&otherFirst, tag: 2), systemFields: Data([2]))
        #expect(details(mineSecond) == PumpDetails(side: .both, leftML: 60, rightML: 50))
        #expect(mineSecond.eventsToUpload(now: now.addingTimeInterval(1300)).map(\.event.id) == ["pump"])
        // The same copy fetched again, before the joined one is sent, changes nothing.
        mineSecond.receiveEvent(try #require(otherFirst.events["pump"]).event, systemFields: Data([2]))
        #expect(details(mineSecond) == PumpDetails(side: .both, leftML: 60, rightML: 50))
        #expect(mineSecond.eventsToUpload(now: now.addingTimeInterval(1300)).map(\.event.id) == ["pump"])
        // The first phone then has both too, with nothing left to send.
        mine.receiveEvent(try sent(&other, tag: 3), systemFields: Data([3]))
        #expect(details(mine) == PumpDetails(side: .both, leftML: 60, rightML: 50))
        #expect(mine.eventsToUpload(now: now.addingTimeInterval(1400)).isEmpty)
    }

    /// An amount taken off in the form, while this phone's own older save comes back, stays off.
    @Test func anAmountTakenOffDoesNotComeBack() throws {
        var mine = running()
        mine.finishPump("pump", leftML: 60, rightML: 50, by: parentB, now: now.addingTimeInterval(1200))
        let finished = try sent(&mine, tag: 1)
        mine.edit("pump", by: parentB, now: now.addingTimeInterval(1500)) { $0.payload?.pump?.rightML = nil }
        mine.receiveEvent(finished, systemFields: Data([1]))
        #expect(details(mine) == PumpDetails(side: .both, leftML: 60))
    }

    /// Undo of a Finish takes back what it gave, and nothing another device gave since.
    @Test func undoOfAFinishTakesBackOnlyItsOwn() throws {
        var data = running()
        let start = try #require(data.events["pump"]?.snapshot)
        data.finishPump("pump", leftML: 60, rightML: nil, by: parentB, now: now.addingTimeInterval(1200))
        let after = try #require(data.events["pump"]?.snapshot)
        var alone = data
        let undone = alone.undoFinishPump("pump", before: start, after: after, by: parentB, now: now.addingTimeInterval(1205))
        #expect(undone)
        #expect(details(alone) == PumpDetails(side: .both))
        #expect(alone.events["pump"]?.event.endedAt == nil, "it runs again")
        // The other phone's right amount came during the Undo card's seconds.
        data.finishPump("pump", leftML: nil, rightML: 50, by: parentA, now: now.addingTimeInterval(1203))
        data.undoFinishPump("pump", before: start, after: after, by: parentB, now: now.addingTimeInterval(1205))
        #expect(details(data) == PumpDetails(side: .both, rightML: 50))
        #expect(data.events["pump"]?.event.endedAt == now.addingTimeInterval(1200), "finished, as it has an amount")
    }

    // MARK: Stop · discard on a phone that hadn't heard the pump had finished

    /// Parent B finished with amounts; Parent A's phone still showed it running and discarded it.
    @Test func aLateDiscardNeverRemovesAFinishedPump() throws {
        var mine = running()
        var other = HouseholdData()
        other.receiveEvent(try sent(&mine, tag: 1), systemFields: Data([1]))
        mine.finishPump("pump", leftML: 60, rightML: 50, by: parentB, now: now.addingTimeInterval(1200))
        let finished = try sent(&mine, tag: 2)
        other.delete("pump", by: parentA, now: now.addingTimeInterval(1500))
        let outcome = other.receiveEvent(finished, systemFields: Data([2]))
        #expect(outcome == .merged(applied: [], overruled: [.deletedAt]))
        #expect(other.events["pump"]?.event.deletedAt == nil)
        #expect(details(other) == PumpDetails(side: .both, leftML: 60, rightML: 50))
        #expect(other.eventsToUpload(now: now.addingTimeInterval(1600)).isEmpty)
    }

    /// The other way round: the discard reached iCloud first, and the Finish was still on its way.
    @Test func aFinishWithAmountsBringsADiscardedPumpBack() throws {
        var mine = running()
        var other = HouseholdData()
        other.receiveEvent(try sent(&mine, tag: 1), systemFields: Data([1]))
        other.delete("pump", by: parentA, now: now.addingTimeInterval(1500))
        let discarded = try sent(&other, tag: 2)
        mine.finishPump("pump", leftML: 60, rightML: 50, by: parentB, now: now.addingTimeInterval(1200))
        mine.receiveEvent(discarded, systemFields: Data([2]))
        #expect(mine.events["pump"]?.event.deletedAt == nil)
        #expect(details(mine) == PumpDetails(side: .both, leftML: 60, rightML: 50))
        // It is sent, and the other phone gets it back too.
        #expect(mine.eventsToUpload(now: now.addingTimeInterval(1600)).map(\.event.id) == ["pump"])
        other.receiveEvent(try sent(&mine, tag: 3), systemFields: Data([3]))
        #expect(other.events["pump"]?.event.deletedAt == nil)
        #expect(details(other) == PumpDetails(side: .both, leftML: 60, rightML: 50))
    }

    /// A finished pump deleted on purpose stays deleted, and so does a discarded one with no amounts.
    @Test func aRealDeleteStillWins() throws {
        var mine = running()
        var other = HouseholdData()
        mine.finishPump("pump", leftML: 60, rightML: 50, by: parentB, now: now.addingTimeInterval(1200))
        other.receiveEvent(try sent(&mine, tag: 1), systemFields: Data([1]))
        other.delete("pump", by: parentA, now: now.addingTimeInterval(1500))
        mine.edit("pump", by: parentB, now: now.addingTimeInterval(1400)) { $0.payload?.note = "sore" }
        let noted = try sent(&mine, tag: 2)
        other.receiveEvent(noted, systemFields: Data([2]))
        #expect(other.events["pump"]?.event.deletedAt != nil)

        var later = running()
        var third = HouseholdData()
        third.receiveEvent(try sent(&later, tag: 1), systemFields: Data([1]))
        later.finishPump("pump", leftML: nil, rightML: nil, by: parentB, now: now.addingTimeInterval(1200))
        third.delete("pump", by: parentA, now: now.addingTimeInterval(1500))
        third.receiveEvent(try sent(&later, tag: 2), systemFields: Data([2]))
        #expect(third.events["pump"]?.event.deletedAt != nil)
    }
}
