import Foundation
import Testing
@testable import FeedingCore

/// A bottle's made-up amount and what was left (`docs/planning/18-feeds-per-kilo.md`, FP5, and
/// Codex's review of the plan, 1, 3 and 4): one rule for the amounts, version 5 whenever a bottle
/// holds one, and the bottles merging as one field.
@Suite("Made-up amounts")
struct MadeUpBottleTests {
    let start = at(2026, 11, 29, 4)

    struct Version4Build: VersionedPayload {
        static var currentVersion: Int { 4 }
        var v: Int
    }

    func feedSnapshot(_ bottles: [Bottle], id: String = "f1") -> EventSnapshot {
        EventSnapshot(event: Event(id: id, babyID: baby, kind: .feed, startedAt: start, endedAt: start.addingTimeInterval(.minutes(20)),
                                   timeZoneID: "Europe/London", loggedBy: parentA, createdAt: start, modifiedAt: start),
                      payload: EventPayload(feed: FeedDetails(bottles: bottles)))
    }

    // MARK: The rule

    @Test func takenIsMadeUpLessWhatWasLeftWithZeroKept() {
        #expect(BottleAmounts.taken(madeUp: 120, left: 30) == 90)
        #expect(BottleAmounts.taken(madeUp: 120, left: 0) == 120)
        #expect(BottleAmounts.taken(madeUp: 120, left: 120) == 0, "a bottle left whole is a measured 0")
        #expect(BottleAmounts.taken(madeUp: 120, left: 125) == nil, "more left than was made up is turned down")
        #expect(BottleAmounts.taken(madeUp: 120, left: -5) == nil)
        #expect(BottleAmounts.taken(madeUp: 0, left: 0) == nil, "a bottle with nothing made up isn't a bottle")
        #expect(BottleAmounts.taken(madeUp: 305, left: 0) == nil, "past the wheels' largest")
    }

    @Test func setAmountsChangesBothOrNothing() {
        var feed = FeedDetails(bottles: [Bottle(id: "b1", milk: .expressed), Bottle(id: "b2", milk: .formula, ml: 60)])
        let first = feed.setAmounts(bottleID: "b1", madeUp: 120, left: 30)
        #expect(first)
        #expect(feed.bottles[0].madeUpML == 120)
        #expect(feed.bottles[0].ml == 90)
        #expect(feed.bottles[0].leftML == 30)
        #expect(feed.bottles[0].finished == false)
        let tooMuchLeft = feed.setAmounts(bottleID: "b2", madeUp: 50, left: 60)
        #expect(!tooMuchLeft)
        #expect(feed.bottles[1] == Bottle(id: "b2", milk: .formula, ml: 60), "a turned-down pair changes nothing")
        let noSuchBottle = feed.setAmounts(bottleID: "nope", madeUp: 50, left: 0)
        #expect(!noSuchBottle)
        let allGone = feed.setAmounts(bottleID: "b2", madeUp: 60, left: 0)
        #expect(allGone)
        #expect(feed.bottles[1].finished == true)
    }

    @Test func aBottleWithoutBothAmountsIsNeitherFinishedNorNot() {
        #expect(Bottle(milk: .formula, ml: 90).finished == nil)
        #expect(Bottle(milk: .formula, madeUpML: 120).finished == nil)
        #expect(Bottle(milk: .formula).finished == nil)
        #expect(Bottle(milk: .formula, ml: 0, madeUpML: 120).finished == false)
    }

    // MARK: Version 5

    @Test func anOrdinaryFeedStaysVersion1AndAMadeUpAmountMakesVersion5() throws {
        let plain = EventPayload(feed: FeedDetails(bottles: [Bottle(milk: .formula, ml: 90)]))
        #expect(plain.v == 1)
        let plainBytes = try PayloadCoder.encode(plain)
        #expect(!String(decoding: plainBytes, as: UTF8.self).contains("madeUpML"))
        #expect(PayloadCoder.decode(Version4Build.self, from: plainBytes) != nil, "every build still reads an ordinary feed")

        let madeUp = EventPayload(feed: FeedDetails(bottles: [Bottle(milk: .formula, ml: 90, madeUpML: 120)]))
        #expect(madeUp.v == 5)
        let bytes = try PayloadCoder.encode(madeUp)
        #expect(PayloadCoder.decode(Version4Build.self, from: bytes) == nil, "an older build leaves it unread, never saves it back")
        #expect(PayloadCoder.decode(EventPayload.self, from: bytes)?.feed?.bottles.first?.madeUpML == 120)
    }

    @Test func addingAMadeUpAmountToAnOldFeedRaisesItsVersion() throws {
        var payload = try #require(PayloadCoder.decode(EventPayload.self, from: PayloadCoder.encode(
            EventPayload(feed: FeedDetails(bottles: [Bottle(id: "b1", milk: .expressed, ml: 90)]))))
        )
        #expect(payload.v == 1)
        payload.feed?.setAmounts(bottleID: "b1", madeUp: 120, left: 30)
        #expect(payload.v == 5)
    }

    @Test func theVersionIsCheckedWhereTheDetailsAreWritten() throws {
        var payload = EventPayload(feed: FeedDetails(bottles: [Bottle(milk: .expressed, ml: 90, madeUpML: 120)]))
        payload.v = 1  // however it came to be low
        let bytes = try PayloadCoder.encode(payload)
        #expect(PayloadCoder.decode(Version4Build.self, from: bytes) == nil)
        #expect(PayloadCoder.decode(EventPayload.self, from: bytes)?.v == 5)
    }

    @Test func theVersionNeverGoesDownWhenTheMadeUpAmountIsTakenOut() {
        var payload = EventPayload(feed: FeedDetails(bottles: [Bottle(id: "b1", milk: .expressed, ml: 90, madeUpML: 120)]))
        payload.feed?.bottles[0].madeUpML = nil
        #expect(payload.v == 5)
    }

    // MARK: Merging

    func stamped(_ snapshot: EventSnapshot, _ field: EventField, at time: Date, by member: MemberID,
                 edit: (inout EventSnapshot) -> Void) -> EventSnapshot {
        var copy = snapshot
        edit(&copy)
        copy.payload?.setStamp(field, FieldStamp(at: time, by: member))
        copy.event.modifiedAt = time
        return copy
    }

    @Test func aMadeUpAmountMergesIntoAnOldCopyAsVersion5() throws {
        let base = feedSnapshot([Bottle(id: "b1", milk: .expressed, ml: 90)])
        let mine = stamped(base, .bottles, at: start.addingTimeInterval(60), by: parentA) {
            $0.payload?.feed?.setAmounts(bottleID: "b1", madeUp: 120, left: 30)
        }
        let result = merge(local: mine, server: base, changedLocally: [.bottles])
        #expect(result.applied == [.bottles])
        #expect(result.snapshot.payload?.feed?.bottles.first?.madeUpML == 120)
        #expect(result.snapshot.payload?.v == 5)
    }

    @Test func theTwoAmountsTravelTogetherAndTheLaterChangeWins() {
        let base = feedSnapshot([Bottle(id: "b1", milk: .expressed, ml: 90)])
        let onA = stamped(base, .bottles, at: start.addingTimeInterval(60), by: parentA) {
            $0.payload?.feed?.setAmounts(bottleID: "b1", madeUp: 120, left: 30)
        }
        let onB = stamped(base, .bottles, at: start.addingTimeInterval(90), by: parentB) {
            $0.payload?.feed?.bottles[0].ml = 100
        }
        // B's later change wins on both phones, whole: never A's made-up amount with B's taken one.
        let onPhoneA = merge(local: onA, server: onB, changedLocally: [.bottles])
        let onPhoneB = merge(local: onB, server: onA, changedLocally: [.bottles])
        for result in [onPhoneA, onPhoneB] {
            #expect(result.snapshot.payload?.feed?.bottles == [Bottle(id: "b1", milk: .expressed, ml: 100)])
        }
    }

    @Test func aNoteMergesBesideTheBottlesAndKeepsVersion5() {
        let base = feedSnapshot([Bottle(id: "b1", milk: .expressed, ml: 90, madeUpML: 120)])
        let mine = stamped(base, .note, at: start.addingTimeInterval(60), by: parentB) { $0.payload?.note = "Sleepy" }
        let result = merge(local: mine, server: base, changedLocally: [.note])
        #expect(result.snapshot.payload?.note == "Sleepy")
        #expect(result.snapshot.payload?.feed?.bottles.first?.madeUpML == 120)
        #expect(result.snapshot.payload?.v == 5)
    }

    // MARK: An editor's save

    @Test func anEditorsSaveKeepsTheOtherPhonesChangeToABottleItLeftAlone() {
        let a = Bottle(id: "a", milk: .expressed, ml: 90), b = Bottle(id: "b", milk: .formula, ml: 60)
        let original = [a, b]
        var draft = original
        draft[0].madeUpML = 120  // this phone adds a's made-up amount
        draft.append(Bottle(id: "c", milk: .formula, ml: 30))  // and a new bottle
        var current = original
        current[1].ml = 70  // meanwhile the other phone corrects b
        current.append(Bottle(id: "d", milk: .expressed, ml: 20))  // and adds one
        let result = FeedDetails.bottlesAfterEdit(original: original, draft: draft, current: current)
        #expect(result == [Bottle(id: "a", milk: .expressed, ml: 90, madeUpML: 120), Bottle(id: "b", milk: .formula, ml: 70),
                           Bottle(id: "d", milk: .expressed, ml: 20), Bottle(id: "c", milk: .formula, ml: 30)])
    }

    @Test func aDeleteStandsUnlessTheOtherPhoneChangedThatBottle() {
        let a = Bottle(id: "a", milk: .expressed, ml: 90), b = Bottle(id: "b", milk: .formula, ml: 60)
        #expect(FeedDetails.bottlesAfterEdit(original: [a, b], draft: [b], current: [a, b]) == [b])
        var changed = a
        changed.ml = 100
        #expect(FeedDetails.bottlesAfterEdit(original: [a, b], draft: [b], current: [changed, b]) == [changed, b])
    }

    // MARK: The watch (FP8; Codex review of the plan, 6 and 7)

    func finishedFeed(_ data: inout HouseholdData) throws -> (feed: EventSnapshot, bottleID: String) {
        data.put(PlainRecord(type: .baby, name: baby, modifiedAt: start,
                             payload: try? PayloadCoder.encode(BabyPayload(name: "Baby", birthDate: date("2026-11-04")))))
        _ = data.quickStartFeed(babyID: baby, bottle: .expressed, by: parentA, timeZoneID: "Europe/London", now: start)
        guard case .finished(let feed) = data.quickFinishFeed(babyID: baby, by: parentA, now: start.addingTimeInterval(1200)) else {
            throw CancellationError()
        }
        return (feed, try #require(feed.payload?.feed?.bottles.first?.id))
    }

    func tap(_ action: WatchAction, in data: inout HouseholdData, at time: Date) -> WatchOutcome {
        data.applyWatchAction(WatchActionRequest(action: action, at: time), babyID: baby, by: parentA,
                              timeZoneID: "Europe/London", now: time)
    }

    @Test func theWatchsTwoAmountsGoOnABottleWaitingForThem() throws {
        var data = HouseholdData()
        let (feed, bottleID) = try finishedFeed(&data)
        let later = start.addingTimeInterval(1300)
        #expect(tap(.amounts(feedID: feed.id, bottleID: bottleID, madeUp: 120, left: 30), in: &data, at: later) == .applied)
        let bottle = data.events[feed.id]?.snapshot.payload?.feed?.bottles.first
        #expect(bottle?.madeUpML == 120)
        #expect(bottle?.ml == 90)
        #expect(data.events[feed.id]?.snapshot.payload?.v == 5)
        #expect(tap(.amounts(feedID: feed.id, bottleID: bottleID, madeUp: 120, left: 30), in: &data, at: later) == .unchanged,
                "the same tap twice changes nothing")
    }

    @Test func aLateWatchTapNeverReplacesANewerAnswer() throws {
        var data = HouseholdData()
        let (feed, bottleID) = try finishedFeed(&data)
        let later = start.addingTimeInterval(1300)
        #expect(tap(.amount(feedID: feed.id, bottleID: bottleID, ml: 100), in: &data, at: later) == .applied)
        #expect(tap(.amounts(feedID: feed.id, bottleID: bottleID, madeUp: 120, left: 30), in: &data, at: later) == .refused,
                "the bottle got its amount meanwhile")
        #expect(data.events[feed.id]?.snapshot.payload?.feed?.bottles.first?.ml == 100)
    }

    @Test func anOlderWatchsAmountNeverOverwritesTheTwoAmounts() throws {
        var data = HouseholdData()
        let (feed, bottleID) = try finishedFeed(&data)
        let later = start.addingTimeInterval(1300)
        _ = tap(.amounts(feedID: feed.id, bottleID: bottleID, madeUp: 120, left: 30), in: &data, at: later)
        #expect(tap(.amount(feedID: feed.id, bottleID: bottleID, ml: 150), in: &data, at: later) == .refused)
        _ = data.applyWatch(WatchRequest(command: .setAmount(feedID: feed.id, bottleID: bottleID, ml: 150), at: later),
                            babyID: baby, by: parentA, timeZoneID: "Europe/London")
        let bottle = data.events[feed.id]?.snapshot.payload?.feed?.bottles.first
        #expect(bottle?.ml == 90)
        #expect(bottle?.madeUpML == 120)
    }

    @Test func amountsThatDontFitAreTurnedDown() throws {
        var data = HouseholdData()
        let (feed, bottleID) = try finishedFeed(&data)
        let later = start.addingTimeInterval(1300)
        #expect(tap(.amounts(feedID: feed.id, bottleID: bottleID, madeUp: 60, left: 90), in: &data, at: later) == .refused)
        #expect(tap(.amounts(feedID: feed.id, bottleID: "nope", madeUp: 60, left: 0), in: &data, at: later) == .refused)
        #expect(data.events[feed.id]?.snapshot.payload?.feed?.bottles.first?.ml == nil)
    }

    /// A running feed never holds a made-up amount, so an older build can always finish it.
    @Test func undoOfFinishDropsTheMadeUpAmountsAndTheVersion() throws {
        var data = HouseholdData()
        let (feed, bottleID) = try finishedFeed(&data)
        let later = start.addingTimeInterval(1300)
        _ = tap(.amounts(feedID: feed.id, bottleID: bottleID, madeUp: 120, left: 30), in: &data, at: later)
        #expect(data.events[feed.id]?.snapshot.payload?.v == 5)
        let reopened = data.edit(feed.id, by: parentA, now: later) { $0.event.endedAt = nil }
        #expect(reopened)
        let bottle = data.events[feed.id]?.snapshot.payload?.feed?.bottles.first
        #expect(bottle?.madeUpML == nil)
        #expect(bottle?.ml == 90, "the amount taken stays")
        #expect(data.events[feed.id]?.snapshot.payload?.v == 1)
        struct Version4Build: VersionedPayload {
            static var currentVersion: Int { 4 }
            var v: Int
        }
        #expect(PayloadCoder.decode(Version4Build.self, from: data.events[feed.id]?.event.payload) != nil, "an older build reads it")
    }

    @Test func aFeedAddedAsRunningNeverHoldsAMadeUpAmount() {
        var data = HouseholdData()
        let id = data.add(kind: .feed, babyID: baby, startedAt: start,
                          payload: EventPayload(feed: FeedDetails(bottles: [Bottle(milk: .formula, ml: 60, madeUpML: 90)])),
                          by: parentA, timeZoneID: "Europe/London", now: start)
        #expect(data.events[id]?.snapshot.payload?.feed?.bottles.first?.madeUpML == nil)
        #expect(data.events[id]?.snapshot.payload?.v == 1)
    }

    @Test func thePhoneListsTheNewTap() {
        #expect(WatchCapability.all.contains(WatchCapability.bottleAmounts))
        #expect(WatchActionRequest(action: .amounts(feedID: "f", bottleID: "b", madeUp: 60, left: 0), at: start).capability
                == WatchCapability.bottleAmounts)
    }

    // MARK: Where the wheel starts

    @Test func theMadeUpWheelStartsFromTheLastMadeUpAmount() {
        let older = feedSnapshot([Bottle(milk: .expressed, ml: 90, madeUpML: 120)], id: "old")
        var newer = feedSnapshot([Bottle(milk: .expressed, ml: 100)], id: "new")
        newer.event.startedAt = start.addingTimeInterval(.hours(3))
        #expect(lastMadeUpAmount([older, newer], babyID: baby, milk: .expressed) == 120)
        #expect(lastMadeUpAmount([newer], babyID: baby, milk: .expressed) == 100, "before any made-up amount, the last taken")
        #expect(lastMadeUpAmount([], babyID: baby, milk: .expressed) == nil)
    }
}
