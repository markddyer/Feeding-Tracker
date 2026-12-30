import Foundation
import Testing
@testable import FeedingCore

/// Logging a feed for the other parent as for yourself (`docs/planning/27-the-other-parents-feed.md`):
/// either parent changes a running feed whoever started it, and a feed started for the other
/// parent is theirs on both phones and both watches.
struct OthersFeedTests {
    let now = at(2026, 12, 23, 3, 10)
    let zone = "Europe/London"
    let names: [MemberID: String] = [parentA: "Alex", parentB: "Sam"]
    let colours: [MemberID: String] = [parentA: "lavender", parentB: "teal"]

    func household() -> HouseholdData {
        var data = HouseholdData()
        data.put(PlainRecord(type: .baby, name: baby, modifiedAt: now,
                             payload: try? PayloadCoder.encode(BabyPayload(name: "Baby", birthDate: date("2026-11-04")))))
        return data
    }

    func state(_ data: HouseholdData, me: MemberID = parentA, at time: Date? = nil) -> WatchState {
        data.watchState(me: me, names: names, colours: colours, bottleOnly: false, lookSetting: .automatic, now: time ?? now)
    }

    func apply(_ data: inout HouseholdData, _ command: WatchCommand, by member: MemberID = parentA,
               at time: Date) -> WatchOutcome {
        data.applyWatchRequest(WatchRequest(command: command, at: time), babyID: baby, by: member, timeZoneID: zone)
    }

    // MARK: Whose feed

    @Test func aFeedIsItsDoneByElseWhoStartedIt() throws {
        var data = household()
        let mine = data.startFeed(babyID: baby, side: .left, by: parentA, timeZoneID: zone, now: now)
        #expect(data.events[mine]?.event.feeder == parentA)
        _ = data.finishFeed(mine, by: parentA, now: now.addingTimeInterval(600))
        let forSam = data.startFeed(babyID: baby, side: nil, bottle: .formula, madeUp: 120, doneBy: parentB, by: parentA,
                                    timeZoneID: zone, now: now.addingTimeInterval(3600))
        let event = try #require(data.events[forSam]?.event)
        #expect(event.loggedBy == parentA)
        #expect(event.feeder == parentB, "started for Sam: Sam's feed")
        #expect(WhoDidIt.answer(for: try #require(data.events[forSam]?.snapshot), breastfeeder: nil).member == parentB,
                "and counted as Sam's")
    }

    /// A feed started for Sam on Alex's phone is Sam's on both watches: Sam's watch shows it as
    /// theirs, with its Finish on the face; Alex's names Sam.
    @Test func aFeedStartedForTheOtherParentIsTheirsOnBothWatches() {
        var data = household()
        let id = data.startFeed(babyID: baby, side: nil, bottle: .formula, madeUp: 120, doneBy: parentB, by: parentA,
                                timeZoneID: zone, now: now)
        let alex = state(data, me: parentA)
        #expect(alex.running?.mine == false)
        #expect(alex.running?.byName == "Sam")
        #expect(alex.faceButton == .others(feedID: id, since: now, name: "Sam"))
        let sam = state(data, me: parentB)
        #expect(sam.running?.mine == true)
        #expect(sam.faceButton == .finish(feedID: id, since: now))
    }

    // MARK: The watch's taps on the other parent's feed

    @Test func theWatchChangesTheOtherParentsSide() throws {
        var data = household()
        let id = data.startFeed(babyID: baby, side: .left, by: parentB, timeZoneID: zone, now: now)
        #expect(apply(&data, .switchSide(feedID: id, side: .right), at: now.addingTimeInterval(300)) == .applied)
        let breast = try #require(data.events[id]?.snapshot.payload?.feed?.breast)
        #expect(breast.map(\.side) == [.left, .right])
        #expect(apply(&data, .switchSide(feedID: id, side: .right), at: now.addingTimeInterval(320)) == .unchanged)
    }

    /// Stop · discard from either watch removes a running feed, but a late tap never removes the
    /// other parent's feed once it has finished.
    @Test func theWatchDiscardsARunningFeedButNotTheOtherParentsFinishedOne() {
        var data = household()
        let running = data.startFeed(babyID: baby, side: .left, by: parentB, timeZoneID: zone, now: now)
        #expect(apply(&data, .discard(feedID: running), at: now.addingTimeInterval(60)) == .applied)
        #expect(data.events[running]?.event.deletedAt != nil)

        let finished = data.startFeed(babyID: baby, side: .left, by: parentB, timeZoneID: zone, now: now.addingTimeInterval(600))
        _ = data.finishFeed(finished, by: parentB, now: now.addingTimeInterval(1200))
        #expect(apply(&data, .discard(feedID: finished), at: now.addingTimeInterval(1300)) == .refused)
        #expect(data.events[finished]?.event.deletedAt == nil)
    }

    /// The watch's own copy shows a side tap at once, on the other parent's feed too.
    @Test func theWatchsCopyShowsTheSideAtOnce() {
        var data = household()
        let id = data.startFeed(babyID: baby, side: .left, by: parentB, timeZoneID: zone, now: now)
        let watch = state(data).applying(WatchRequest(command: .switchSide(feedID: id, side: .right), at: now.addingTimeInterval(60)))
        #expect(watch.running?.side == .right)
    }

    /// The other parent's Finish, then this parent's details: the other parent's phone and watch
    /// no longer offer to add them, as the feed has them.
    @Test func detailsAddedByTheParentWhoFinishedEndTheOffer() {
        var data = household()
        let id = data.startFeed(babyID: baby, side: nil, bottle: .formula, madeUp: 120, by: parentB, timeZoneID: zone, now: now)
        _ = data.finishFeed(id, by: parentA, now: now.addingTimeInterval(900))
        #expect(state(data, me: parentB, at: now.addingTimeInterval(960)).lastFeed?.finishedForMe == true)
        let bottleID = data.events[id]!.snapshot.payload!.feed!.bottles[0].id
        let amounts = WatchActionRequest(action: .amounts(feedID: id, bottleID: bottleID, madeUp: 120, left: 30),
                                         at: now.addingTimeInterval(950))
        #expect(data.applyWatchAction(amounts, babyID: baby, by: parentA, timeZoneID: zone, now: now.addingTimeInterval(950)) == .applied)
        #expect(data.events[id]?.snapshot.payload?.feed?.bottles.first?.ml == 90)
        #expect(state(data, me: parentB, at: now.addingTimeInterval(960)).lastFeed?.finishedForMe == nil)
    }

    /// The offer goes to the parent whose feed it is: a feed started for Sam and finished by Alex
    /// offers its details on Sam's watch, not Alex's.
    @Test func theOfferGoesToTheParentWhoseFeedItIs() {
        var data = household()
        let id = data.startFeed(babyID: baby, side: nil, bottle: .formula, madeUp: 120, doneBy: parentB, by: parentA,
                                timeZoneID: zone, now: now)
        _ = data.finishFeed(id, by: parentA, now: now.addingTimeInterval(900))
        #expect(state(data, me: parentB, at: now.addingTimeInterval(960)).lastFeed?.finishedForMe == true)
        #expect(state(data, me: parentA, at: now.addingTimeInterval(960)).lastFeed?.finishedForMe == nil)
    }

    // MARK: Fixes from Codex's review (30 Dec 2026)

    /// A Stop that arrives after the feed was finished removes nothing, though this parent started
    /// the feed for the other one: from the watch, and from the phone's question left open.
    @Test func aLateStopNeverRemovesAFinishedFeed() {
        var data = household()
        let id = data.startFeed(babyID: baby, side: nil, bottle: .formula, madeUp: 120, doneBy: parentB, by: parentA,
                                timeZoneID: zone, now: now)
        _ = data.finishFeed(id, by: parentB, now: now.addingTimeInterval(900))
        #expect(apply(&data, .discard(feedID: id), by: parentA, at: now.addingTimeInterval(600)) == .refused)
        let removed = data.discardRunningFeed(id, by: parentA, now: now.addingTimeInterval(960))
        #expect(!removed)
        #expect(data.events[id]?.event.deletedAt == nil)
        #expect(data.events[id]?.event.endedAt == now.addingTimeInterval(900))
    }

    /// Finish, Undo and Stop on a watch out of reach: Stop can arrive before the Undo. The feed goes,
    /// and the Undo then changes nothing.
    @Test func stopAfterAnUndoOfFinishStillRemovesTheFeed() {
        var data = household()
        let id = data.startFeed(babyID: baby, side: .left, by: parentA, timeZoneID: zone, now: now)
        let end = now.addingTimeInterval(600)
        #expect(apply(&data, .finish(feedID: id), at: end) == .applied)
        #expect(apply(&data, .discard(feedID: id), at: end.addingTimeInterval(20)) == .applied)
        let undo = WatchActionRequest(action: .undoFinish(feedID: id, end: end), at: end.addingTimeInterval(10))
        let outcome = data.applyWatchAction(undo, babyID: baby, by: parentA, timeZoneID: zone, now: end.addingTimeInterval(30))
        #expect(outcome == .refused)
        #expect(data.events[id]?.event.deletedAt != nil)
        #expect(data.feedInProgress(babyID: baby) == nil)
    }

    /// The other parent's Finish is never undone by it.
    @Test func stopAfterTheOtherParentsFinishRemovesNothing() {
        var data = household()
        let id = data.startFeed(babyID: baby, side: .left, by: parentA, timeZoneID: zone, now: now)
        #expect(apply(&data, .finish(feedID: id), by: parentB, at: now.addingTimeInterval(600)) == .applied)
        #expect(apply(&data, .discard(feedID: id), by: parentA, at: now.addingTimeInterval(700)) == .refused)
        #expect(data.events[id]?.event.deletedAt == nil)
    }

    @Test func stopRemovesARunningFeedForEitherParent() {
        for member in [parentA, parentB] {
            var data = household()
            let id = data.startFeed(babyID: baby, side: .left, by: parentB, timeZoneID: zone, now: now)
            let removed = data.discardRunningFeed(id, by: member, now: now.addingTimeInterval(60))
            #expect(removed)
            #expect(data.feedInProgress(babyID: baby) == nil)
        }
    }

    /// Finish, then Undo, on the watch before the phone answers: the feed is still Sam's.
    @Test func undoOfFinishKeepsWhoseFeedItIs() {
        var data = household()
        let id = data.startFeed(babyID: baby, side: .left, by: parentB, timeZoneID: zone, now: now)
        let finished = state(data).applying(WatchRequest(command: .finish(feedID: id), at: now.addingTimeInterval(600)))
        let undone = finished.applying(WatchActionRequest(action: .undoFinish(feedID: id, end: now.addingTimeInterval(600)),
                                                          at: now.addingTimeInterval(605)))
        #expect(undone.running?.mine == false)
        #expect(undone.running?.byName == "Sam")
        #expect(undone.running?.byColour == "teal")
        // The same from the phone's own finished feed.
        _ = data.finishFeed(id, by: parentA, now: now.addingTimeInterval(600))
        let later = state(data, at: now.addingTimeInterval(610))
            .applying(WatchActionRequest(action: .undoFinish(feedID: id, end: now.addingTimeInterval(600)), at: now.addingTimeInterval(612)))
        #expect(later.running?.byName == "Sam")
        #expect(later.running?.mine == false)
    }

    /// "Breastfeed (Sam)" on a bottle-only watch is Sam's before the phone answers, and stays this
    /// parent's on a phone that doesn't know the other parent's feed yet.
    @Test func aStartForTheOtherParentIsTheirsAtOnce() {
        let start = WatchRequest(command: .start(feedID: "f", bottle: nil, bottleID: "b", doneBy: parentB), at: now)
        let shown = state(household()).applying(start)
        #expect(shown.running?.mine == false)
        #expect(shown.running?.byName == "Sam")
        var older = state(household())
        older.capabilities = older.capabilities?.filter { $0 != WatchCapability.othersFeed }
        #expect(older.applying(start).running?.mine == true)
    }

    /// The first answer closes both panels: once Sam gives the amount, Alex's phone and watch stop
    /// asking, though sides and another milk could still be added.
    @Test func theOtherParentsAnswerClosesThisPanel() throws {
        var data = household()
        let id = data.startFeed(babyID: baby, side: nil, bottle: .formula, madeUp: 120, doneBy: parentB, by: parentA,
                                timeZoneID: zone, now: now)
        _ = data.finishFeed(id, by: parentA, now: now.addingTimeInterval(900))
        #expect(data.events[id]?.snapshot.detailsAnswered(byOtherThan: parentA) == false)
        let bottleID = try #require(data.events[id]?.snapshot.payload?.feed?.bottles.first?.id)
        let amounts = WatchActionRequest(action: .amounts(feedID: id, bottleID: bottleID, madeUp: 120, left: 0),
                                         at: now.addingTimeInterval(930))
        _ = data.applyWatchAction(amounts, babyID: baby, by: parentB, timeZoneID: zone, now: now.addingTimeInterval(930))
        let feed = try #require(data.events[id]?.snapshot)
        #expect(feed.detailsAnswered(byOtherThan: parentA))
        #expect(!feed.detailsAnswered(byOtherThan: parentB), "the parent who answered may add more")
        #expect(state(data, me: parentA, at: now.addingTimeInterval(960)).lastFeed?.answeredElsewhere == true)
        #expect(state(data, me: parentB, at: now.addingTimeInterval(960)).lastFeed?.answeredElsewhere == nil)
    }

    /// Finish closes the running side itself, which is no answer: the other parent's phone still asks.
    @Test func finishAloneIsNoAnswer() throws {
        var data = household()
        let id = data.startFeed(babyID: baby, side: .left, by: parentB, timeZoneID: zone, now: now)
        _ = data.finishFeed(id, by: parentA, now: now.addingTimeInterval(900))
        #expect(try #require(data.events[id]?.snapshot).detailsAnswered(byOtherThan: parentB) == false)
    }

    /// A phone that understands the other parent's feed says so to its watch.
    @Test func thePhoneListsTheOtherParentsFeed() {
        #expect(WatchCapability.all.contains(WatchCapability.othersFeed))
    }
}
