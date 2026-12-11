import Foundation
import Testing
@testable import FeedingCore

/// Each entry's details unpacked once and kept (`PayloadMemo`), and the faster check for entries
/// logged on both phones (`docs/planning/24-faster-screens.md`).
@Suite("Faster screens")
struct FasterScreensTests {
    let start = at(2026, 12, 6, 9)

    func feed(_ details: FeedDetails, id: String = "f1") -> Event {
        Event(id: id, babyID: baby, kind: .feed, startedAt: start, timeZoneID: "Europe/London", loggedBy: parentA,
              createdAt: start, modifiedAt: start, payload: try? PayloadCoder.encode(EventPayload(feed: details)))
    }

    let left = FeedDetails(breast: [BreastSegment(side: .left, durationSeconds: 600)])
    let bottle = FeedDetails(bottles: [Bottle(milk: .formula, ml: 90)])

    // MARK: Saved at once (Codex's review of the background save)

    /// A household with one feed, already sent (past its undo window), and the feed's ID.
    func withFeed() -> (data: HouseholdData, id: String) {
        var data = HouseholdData()
        let id = data.startFeed(babyID: baby, side: .left, by: parentA, timeZoneID: "Europe/London", now: start)
        data.endUndoWindows()
        return (data, id)
    }

    @Test func aFeedThatGoesIsSavedAtOnce() {
        let (before, id) = withFeed()
        var deleted = before
        let wasDeleted = deleted.delete(id, by: parentA, now: start.addingTimeInterval(60))
        #expect(wasDeleted)
        #expect(deleted.mustBeSavedAtOnce(after: before))
        var discarded = before
        let wasDiscarded = discarded.discardFeed(id, by: parentA, now: start.addingTimeInterval(60))
        #expect(wasDiscarded)
        #expect(discarded.mustBeSavedAtOnce(after: before))
        // Stop · discard inside the undo window takes the feed out of the file altogether.
        var fresh = HouseholdData()
        let freshID = fresh.startFeed(babyID: baby, side: .left, by: parentA, timeZoneID: "Europe/London", now: start)
        var gone = fresh
        let wasGone = gone.discardFeed(freshID, by: parentA, now: start.addingTimeInterval(5))
        #expect(wasGone)
        #expect(gone.events[freshID] == nil)
        #expect(gone.mustBeSavedAtOnce(after: fresh))
    }

    /// Either way: a later start can move an alarm across the night's start (Codex's second review).
    @Test func aStartMovedEitherWayIsSavedAtOnce() {
        let (before, id) = withFeed()
        var earlier = before
        let movedEarlier = earlier.edit(id, by: parentA, now: start) { $0.event.startedAt = start.addingTimeInterval(-600) }
        #expect(movedEarlier)
        #expect(earlier.mustBeSavedAtOnce(after: before))
        var later = before
        let movedLater = later.edit(id, by: parentA, now: start) { $0.event.startedAt = start.addingTimeInterval(600) }
        #expect(movedLater)
        #expect(later.mustBeSavedAtOnce(after: before))
    }

    /// A lost first feed would leave no alarm at all (Codex's second review).
    @Test func aNewFeedOrOnePutBackIsSavedAtOnce() {
        let empty = HouseholdData()
        var first = empty
        first.startFeed(babyID: baby, side: .left, by: parentA, timeZoneID: "Europe/London", now: start)
        #expect(first.mustBeSavedAtOnce(after: empty))
        let (before, id) = withFeed()
        var another = before
        another.startFeed(babyID: baby, side: .right, by: parentB, timeZoneID: "Europe/London", now: start.addingTimeInterval(3600))
        #expect(another.mustBeSavedAtOnce(after: before))
        var deleted = before
        let wasDeleted = deleted.delete(id, by: parentA, now: start.addingTimeInterval(60))
        #expect(wasDeleted)
        var putBack = deleted
        let wasRestored = putBack.restore(id, by: parentA, now: start.addingTimeInterval(90))
        #expect(wasRestored)
        #expect(putBack.mustBeSavedAtOnce(after: deleted))
    }

    @Test func theServersTimeCountsOnlyWhenItMakesTheStartEarlier() {
        let (before, id) = withFeed()
        var onTime = before
        onTime.didUploadEvent(id, sentRevision: 1, systemFields: Data(), serverCreatedAt: start.addingTimeInterval(5))
        #expect(onTime.events[id]?.event.serverCreatedAt != nil)
        #expect(!onTime.mustBeSavedAtOnce(after: before))
        // This phone's clock ran 10 minutes fast: the alarms count from the server's time.
        var fastClock = before
        fastClock.didUploadEvent(id, sentRevision: 1, systemFields: Data(), serverCreatedAt: start.addingTimeInterval(-600))
        #expect(fastClock.mustBeSavedAtOnce(after: before))
    }

    @Test func endsDetailsAndOtherEntriesAreSavedInTheBackground() {
        let (before, id) = withFeed()
        var finished = before
        let wasFinished = finished.finishFeed(id, by: parentA, now: start.addingTimeInterval(900))
        #expect(wasFinished)
        #expect(!finished.mustBeSavedAtOnce(after: before))
        var details = before
        let changed = details.switchSide(id, to: .right, by: parentA, now: start.addingTimeInterval(300))
        #expect(changed)
        #expect(details.events[id]?.event.payload != before.events[id]?.event.payload)
        #expect(!details.mustBeSavedAtOnce(after: before))
        var withNappy = before
        let nappy = withNappy.add(kind: .nappy, babyID: baby, startedAt: start,
                                  payload: EventPayload(nappy: NappyDetails(wee: true, poo: false)),
                                  by: parentA, timeZoneID: "Europe/London", now: start)
        #expect(!withNappy.mustBeSavedAtOnce(after: before))
        // No alarm counts from a nappy, so its delete waits for the background too.
        var nappyGone = withNappy
        let nappyDeleted = nappyGone.delete(nappy, by: parentA, now: start)
        #expect(nappyDeleted)
        #expect(!nappyGone.mustBeSavedAtOnce(after: withNappy))
    }

    @Test func settingsAndTheRotaAreSavedAtOnce() {
        let (before, _) = withFeed()
        var setting = before
        setting.putSetting(["Vitamin D", "Iron"], key: SettingKey.medicines, now: start)
        #expect(setting.mustBeSavedAtOnce(after: before))
        var rota = before
        rota.setRota(rotaFrom13Nov, by: parentA, now: start)
        #expect(rota.mustBeSavedAtOnce(after: before))
    }

    // MARK: The kept details

    @Test func theKeptDetailsAreTheUnpackedOnes() {
        let event = feed(left)
        let fresh = PayloadCoder.decode(EventPayload.self, from: event.payload)
        #expect(event.decodedPayload == fresh)
        // Read again: the kept copy, still the same.
        #expect(event.decodedPayload == fresh)
        #expect(EventSnapshot(event: event).payload == fresh)
    }

    @Test func aChangedPayloadIsUnpackedAgain() throws {
        var event = feed(left)
        #expect(event.decodedPayload?.feed == left)
        event.payload = try PayloadCoder.encode(EventPayload(feed: bottle))
        #expect(event.decodedPayload?.feed == bottle)
        event.payload = nil
        #expect(event.decodedPayload == nil)
    }

    @Test func aCopyKeepsItsOwnDetailsWhenTheOtherChanges() throws {
        let before = feed(left)
        _ = before.decodedPayload
        var after = before
        after.payload = try PayloadCoder.encode(EventPayload(feed: bottle))
        #expect(after.decodedPayload?.feed == bottle)
        #expect(before.decodedPayload?.feed == left)
        // And the other way round: the copy read first, the original after.
        let first = feed(left)
        var second = first
        second.payload = try PayloadCoder.encode(EventPayload(feed: bottle))
        #expect(second.decodedPayload?.feed == bottle)
        #expect(first.decodedPayload?.feed == left)
    }

    @Test func unreadableDetailsStayNil() {
        var event = feed(left)
        event.payload = Data("not json".utf8)
        #expect(event.decodedPayload == nil)
        #expect(event.decodedPayload == nil)
    }

    @Test func theKeptDetailsNeverChangeEqualityOrHashing() {
        let unread = feed(left)
        let read = unread
        _ = read.decodedPayload
        let other = feed(left)
        _ = other.decodedPayload
        #expect(unread == read)
        #expect(unread == other)
        #expect(unread.hashValue == other.hashValue)
        #expect(Set([unread, read, other]).count == 1)
    }

    @Test func theFileHoldsTheSameFieldsAsBefore() throws {
        let full = Event(id: "e1", babyID: baby, kind: .sleep, startedAt: start, endedAt: start.addingTimeInterval(60),
                         timeZoneID: "Europe/London", loggedBy: parentA, createdAt: start, modifiedAt: start, deletedAt: start,
                         schemaVersion: 2, payload: Data([1, 2, 3]), serverCreatedAt: start,
                         savedStart: SavedStart(start: start, at: start), doneBy: parentB, wakeID: "w",
                         gotUpBy: parentA, gotUpFor: "f")
        _ = full.decodedPayload
        let object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(full)) as? [String: Any])
        #expect(Set(object.keys) == ["id", "babyID", "kind", "startedAt", "endedAt", "timeZoneID", "loggedBy", "createdAt",
                                     "modifiedAt", "deletedAt", "schemaVersion", "payload", "serverCreatedAt", "savedStart", "doneBy",
                                     "wakeID", "gotUpBy", "gotUpFor"])
        let back = try JSONDecoder().decode(Event.self, from: JSONEncoder().encode(full))
        #expect(back == full)
        let bare = Event(id: "e2", babyID: baby, kind: .feed, startedAt: start, timeZoneID: "Europe/London",
                         loggedBy: parentA, createdAt: start, modifiedAt: start)
        let bareObject = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(bare)) as? [String: Any])
        #expect(Set(bareObject.keys) == ["id", "babyID", "kind", "startedAt", "timeZoneID", "loggedBy", "createdAt",
                                         "modifiedAt", "schemaVersion"])
    }

    @Test func anEditShowsItsNewDetails() {
        var data = HouseholdData()
        let id = data.add(kind: .feed, babyID: baby, startedAt: start, endedAt: start.addingTimeInterval(1200),
                          payload: EventPayload(feed: left), by: parentA, timeZoneID: "Europe/London", now: start)
        #expect(data.snapshots.first?.payload?.feed?.breast.map(\.side) == [.left])
        let kept = data
        _ = data.edit(id, by: parentA, now: start.addingTimeInterval(1300)) { $0.payload?.feed?.bottles.append(Bottle(milk: .formula, ml: 60)) }
        #expect(data.snapshots.first?.payload?.feed?.bottles.map(\.ml) == [60])
        #expect(kept.snapshots.first?.payload?.feed?.bottles.isEmpty == true)
    }

    @Test func manyReadersAtOnceGetTheSameDetails() async {
        let event = feed(left)
        let results = await withTaskGroup(of: FeedDetails?.self) { group in
            for _ in 0..<64 { group.addTask { event.decodedPayload?.feed } }
            var all: [FeedDetails?] = []
            for await result in group { all.append(result) }
            return all
        }
        #expect(results.count == 64)
        #expect(results.allSatisfy { $0 == left })
    }

    // MARK: Logged on both phones

    /// The check as it was before 7 Dec 2026, looking at every later entry: the new one must find
    /// the same pairs.
    func pairsTheOldWay(_ entries: [Event], confirmedDistinct: Set<Set<String>>) -> [DuplicatePair] {
        let feeds = entries.filter(\.isLiveFeed).sorted { ($0.startedAt, $0.id) < ($1.startedAt, $1.id) }
        var matched: Set<String> = []
        var pairs: [DuplicatePair] = []
        for (index, feed) in feeds.enumerated() where !matched.contains(feed.id) {
            let candidates = feeds[(index + 1)...].filter { other in
                !matched.contains(other.id) && other.babyID == feed.babyID && other.loggedBy != feed.loggedBy
                    && other.startedAt.timeIntervalSince(feed.startedAt) <= duplicateWindow
                    && !confirmedDistinct.contains([feed.id, other.id])
            }
            guard let partner = candidates.min(by: {
                ($0.startedAt.timeIntervalSince(feed.startedAt), $0.id) < ($1.startedAt.timeIntervalSince(feed.startedAt), $1.id)
            }) else { continue }
            let firstCreated = (feed.createdAt, feed.id) <= (partner.createdAt, partner.id)
            pairs.append(DuplicatePair(kept: firstCreated ? feed.id : partner.id, duplicate: firstCreated ? partner.id : feed.id))
            matched.formUnion([feed.id, partner.id])
        }
        return pairs
    }

    @Test func theFasterCheckFindsTheSamePairs() {
        var random = SeededRandom(seed: 7)
        var found = 0
        defer { #expect(found > 1000, "the rounds found pairs to compare") }
        for round in 0..<200 {
            var events: [Event] = []
            var minute = 0
            for index in 0..<40 {
                // Close together, often exactly on the window's edge, from both parents and two babies.
                minute += [0, 1, 2, 3, 4, 5, 5, 6, 30][Int(random.next() % 9)]
                let at = start.addingTimeInterval(Double(minute) * 60)
                let created = at.addingTimeInterval(Double(random.next() % 120))
                events.append(Event(id: "r\(round)-\(index)", babyID: random.next() % 5 == 0 ? "baby-2" : baby, kind: .feed,
                                    startedAt: at, timeZoneID: "Europe/London", loggedBy: random.next() % 2 == 0 ? parentA : parentB,
                                    createdAt: created, modifiedAt: created, deletedAt: random.next() % 10 == 0 ? at : nil))
            }
            let distinct: Set<Set<String>> = random.next() % 3 == 0 ? [[events[1].id, events[2].id]] : []
            let pairs = duplicateFeeds(events, confirmedDistinct: distinct)
            found += pairs.count
            #expect(pairs == pairsTheOldWay(events, confirmedDistinct: distinct), "round \(round)")
        }
    }
}

/// A small repeatable random number maker, so a failing round can be run again.
struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
