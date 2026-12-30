import Foundation
import Testing
@testable import FeedingCore

/// The start the alarms, Home, the widgets and the watch count from (`Event.effectiveStart`,
/// `docs/planning/25-sync-fixes.md`): the one a parent set, unless a phone's clock ran fast.
@Suite("The start the alarms count from")
struct EffectiveStartTests {
    let made = at(2026, 12, 11, 9, 0)
    let moved = at(2026, 12, 11, 9, 30)
    let now = at(2026, 12, 11, 10, 5)

    /// A feed started and uploaded at 9:00, its start then moved to 9:30 and uploaded at `savedAt`.
    func movedLater(savedAt: Date) -> (data: HouseholdData, id: String) {
        var data = HouseholdData()
        let id = data.startFeed(babyID: baby, side: nil, bottle: .formula, by: parentB, timeZoneID: "Europe/London", now: made)
        data.didUploadEvent(id, sentRevision: 1, systemFields: Data([1]), serverCreatedAt: made,
                            savedStart: SavedStart(start: made, at: made))
        data.edit(id, by: parentB, now: savedAt) { $0.event.startedAt = moved }
        return (data, id)
    }

    /// Found on 11 Dec 2026: History showed the moved start, Home and the alarms the first one.
    @Test func aStartMovedLaterByHandCountsAtOnceOnThisPhone() {
        let (data, _) = movedLater(savedAt: at(2026, 12, 11, 9, 45))
        #expect(data.allEvents.latestFeedStart(babyID: baby, now: now) == moved)
    }

    @Test func itStillCountsOnceItIsUploadedAndOnTheOtherPhone() throws {
        var (data, id) = movedLater(savedAt: at(2026, 12, 11, 9, 45))
        let revision = try #require(data.events[id]?.localRevision)
        data.didUploadEvent(id, sentRevision: revision, systemFields: Data([2]), serverCreatedAt: made,
                            savedStart: SavedStart(start: moved, at: at(2026, 12, 11, 9, 45)))
        #expect(data.allEvents.latestFeedStart(babyID: baby, now: now) == moved)
        var other = HouseholdData()
        other.receiveEvent(try #require(data.events[id]).event, systemFields: Data([2]))
        #expect(other.allEvents.latestFeedStart(babyID: baby, now: now) == moved)
    }

    @Test func theAlarmsFollowTheMovedStart() {
        let (data, _) = movedLater(savedAt: at(2026, 12, 11, 9, 45))
        let alerts = summary(run(data.allEvents, now: now))
        #expect(alerts.first == "windowCloses.alarm@13:30")
        #expect(alerts.contains("backup.alarm@14:00"))
    }

    @Test func aStartMovedEarlierStillCounts() {
        var (data, id) = movedLater(savedAt: at(2026, 12, 11, 9, 45))
        data.edit(id, by: parentB, now: now) { $0.event.startedAt = at(2026, 12, 11, 8, 30) }
        #expect(data.allEvents.latestFeedStart(babyID: baby, now: now) == at(2026, 12, 11, 8, 30))
    }

    // MARK: A clock that runs fast can never make an alarm late

    @Test func aFeedLoggedOnAFastPhoneMovesBackByAsMuch() {
        // 20 minutes fast: the phone said 10:20 when iCloud said 10:00.
        let server = at(2026, 12, 11, 10, 0)
        let live = feed(at(2026, 12, 11, 10, 20), serverCreatedAt: server)
        #expect(live.effectiveStart(now: .distantFuture) == at(2026, 12, 11, 10, 1))
        // An earlier feed, picked on that same fast clock, is as far ahead.
        var earlier = live
        earlier.startedAt = at(2026, 12, 11, 9, 50)
        #expect(earlier.effectiveStart(now: .distantFuture) == at(2026, 12, 11, 9, 31))
    }

    @Test func aStartMovedOnAFastPhoneIsHeldAtItsSave() {
        // Logged on time at 10:00. Moved "to now" at 10:30 on a phone 20 minutes fast.
        var event = feed(at(2026, 12, 11, 10, 0), serverCreatedAt: at(2026, 12, 11, 10, 0))
        event.startedAt = at(2026, 12, 11, 10, 50)
        event.savedStart = SavedStart(start: event.startedAt, at: at(2026, 12, 11, 10, 30))
        #expect(event.effectiveStart(now: .distantFuture) == at(2026, 12, 11, 10, 31))
    }

    /// Adding an amount later saves the record again: the start's own limit stays where it was.
    @Test func aLaterSaveOfTheDetailsDoesNotMoveTheStartLater() {
        var event = feed(at(2026, 12, 11, 10, 50), id: "f", serverCreatedAt: at(2026, 12, 11, 10, 0))
        event.createdAt = at(2026, 12, 11, 10, 0)
        event.savedStart = SavedStart(start: event.startedAt, at: at(2026, 12, 11, 10, 30))
        var data = HouseholdData()
        data.receiveEvent(event, systemFields: Data([1]))
        var again = event
        again.savedStart = SavedStart(start: event.startedAt, at: at(2026, 12, 11, 10, 45))
        data.receiveEvent(again, systemFields: Data([2]))
        #expect(data.allEvents.latestFeedStart(babyID: baby, now: .distantFuture) == at(2026, 12, 11, 10, 31))
        // A copy with no save time of its own keeps what this phone knows.
        again.savedStart = nil
        data.receiveEvent(again, systemFields: Data([3]))
        #expect(data.allEvents.latestFeedStart(babyID: baby, now: .distantFuture) == at(2026, 12, 11, 10, 31))
        // A start moved again has a limit of its own.
        again.startedAt = at(2026, 12, 11, 10, 44)
        again.savedStart = SavedStart(start: again.startedAt, at: at(2026, 12, 11, 10, 46))
        data.receiveEvent(again, systemFields: Data([4]))
        #expect(data.allEvents.latestFeedStart(babyID: baby, now: .distantFuture) == at(2026, 12, 11, 10, 44))
    }

    /// An older copy that arrives late is left out (`RecordMapping.isOlder`, 30 Dec 2026), but when
    /// it says the start was saved earlier than this phone knew, the limit moves earlier with it.
    @Test func anOlderCopyStillGivesTheStartsEarlierLimit() {
        var event = feed(at(2026, 12, 11, 11, 5), id: "f", serverCreatedAt: at(2026, 12, 11, 10, 0))
        event.createdAt = at(2026, 12, 11, 10, 0)
        event.savedStart = SavedStart(start: event.startedAt, at: at(2026, 12, 11, 11, 4))
        var data = HouseholdData()
        data.receiveEvent(event, systemFields: Data([2]))
        #expect(data.allEvents.latestFeedStart(babyID: baby, now: .distantFuture) == at(2026, 12, 11, 11, 5))
        var older = event
        older.payload = Data([0])
        older.savedStart = SavedStart(start: event.startedAt, at: at(2026, 12, 11, 11, 0))
        let before = data
        data.noteOlderCopy(of: older)
        #expect(data.allEvents.latestFeedStart(babyID: baby, now: .distantFuture) == at(2026, 12, 11, 11, 1))
        #expect(data.events["f"]?.event.payload == event.payload)
        #expect(data.events["f"]?.systemFields == Data([2]))
        #expect(data.mustBeSavedAtOnce(after: before))
        // An older copy about another start says nothing of this one.
        older.startedAt = at(2026, 12, 11, 10, 0)
        older.savedStart = SavedStart(start: older.startedAt, at: at(2026, 12, 11, 10, 0))
        data.noteOlderCopy(of: older)
        #expect(data.allEvents.latestFeedStart(babyID: baby, now: .distantFuture) == at(2026, 12, 11, 11, 1))
    }

    /// A clash with the other phone's change merges onto iCloud's copy, limit and all.
    @Test func aMergeKeepsTheLimitOfTheStartItKeeps() throws {
        var mine = HouseholdData()
        let id = mine.startFeed(babyID: baby, side: .left, by: parentA, timeZoneID: "Europe/London", now: made)
        mine.didUploadEvent(id, sentRevision: 1, systemFields: Data([1]), serverCreatedAt: made,
                            savedStart: SavedStart(start: made, at: made))
        var server = try #require(mine.events[id]).event
        mine.edit(id, by: parentA, now: at(2026, 12, 11, 9, 3)) { $0.payload?.note = "x" }
        server.startedAt = moved
        server.savedStart = SavedStart(start: moved, at: at(2026, 12, 11, 9, 10))
        mine.receiveEvent(server, systemFields: Data([2]))
        #expect(mine.events[id]?.event.payload != server.payload)
        #expect(mine.allEvents.latestFeedStart(babyID: baby, now: .distantFuture) == at(2026, 12, 11, 9, 11))
    }

    /// Moved away and back on this phone while the other phone saved another start: the start that
    /// wins keeps the limit it had (Codex's second review, 1).
    @Test func aStartPutBackKeepsItsLimitThroughAMerge() throws {
        let fast = at(2026, 12, 11, 10, 50)
        var event = feed(at(2026, 12, 11, 10, 0), id: "f", serverCreatedAt: at(2026, 12, 11, 10, 0))
        event.payload = try PayloadCoder.encode(EventPayload(feed: FeedDetails()))
        event.startedAt = fast
        event.savedStart = SavedStart(start: fast, at: at(2026, 12, 11, 10, 30))
        var mine = HouseholdData()
        mine.receiveEvent(event, systemFields: Data([1]))
        mine.edit("f", by: parentA, now: at(2026, 12, 11, 11, 0)) { $0.event.startedAt = at(2026, 12, 11, 10, 20) }
        mine.edit("f", by: parentA, now: at(2026, 12, 11, 11, 1)) { $0.event.startedAt = fast }
        var server = event
        server.startedAt = at(2026, 12, 11, 10, 40)
        server.savedStart = SavedStart(start: server.startedAt, at: at(2026, 12, 11, 10, 45))
        mine.receiveEvent(server, systemFields: Data([2]))
        #expect(mine.events["f"]?.event.startedAt == fast)
        #expect(mine.allEvents.latestFeedStart(babyID: baby, now: .distantFuture) == at(2026, 12, 11, 10, 31))
    }

    /// iCloud keeps milliseconds only.
    @Test func theSameStartIsKnownAfterTheTripThroughICloud() {
        let start = Date(timeIntervalSince1970: 1_797_000_000.123_456)
        var event = feed(start, serverCreatedAt: start)
        event.savedStart = SavedStart(start: Date(timeIntervalSince1970: 1_797_000_000.123), at: start.addingTimeInterval(-600))
        #expect(event.effectiveStart(now: .distantFuture) == start.addingTimeInterval(-540))
    }

    /// An entry an older build left in the file has no save time; a fast phone is still caught.
    @Test func anEntryFromAnOlderBuildHasNoSaveTime() throws {
        let event = feed(at(2026, 12, 11, 10, 20), serverCreatedAt: at(2026, 12, 11, 10, 0))
        let back = try JSONDecoder().decode(Event.self, from: JSONEncoder().encode(event))
        #expect(back.savedStart == nil)
        #expect(back.effectiveStart(now: .distantFuture) == at(2026, 12, 11, 10, 1))
    }
}
