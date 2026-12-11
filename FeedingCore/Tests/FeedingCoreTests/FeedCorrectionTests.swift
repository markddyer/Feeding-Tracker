import Foundation
import Testing
@testable import FeedingCore

// The last feed moved earlier, or deleted, with no signal, at night, by the parent who is not on
// duty (the parents' choice A, 11 Dec 2026, `docs/planning/25-sync-fixes.md`). Made-up times.
//
// The night of 13 Nov: Parent A is on duty, and these tests run on Parent B's phone. Feeds at 23:00
// and 02:00, both in iCloud. The window closes 4 hours after a feed's start, the follow-up comes
// 10 minutes later, and the backup 30 minutes after the close.
@Suite("A correction that waits to be sent")
struct FeedCorrectionTests {
    let two = at(2026, 11, 14, 2)

    func sent(_ start: Date, id: String) throws -> Event {
        var event = feed(start, id: id, serverCreatedAt: start)
        event.payload = try PayloadCoder.encode(EventPayload(feed: FeedDetails()))
        event.savedStart = SavedStart(start: start, at: start)
        return event
    }

    func phone() throws -> HouseholdData {
        var data = HouseholdData()
        data.receiveEvent(try sent(at(2026, 11, 13, 23), id: "first"), systemFields: Data([1]))
        data.receiveEvent(try sent(two, id: "last"), systemFields: Data([1]))
        return data
    }

    func move(_ data: inout HouseholdData, to start: Date, at now: Date) {
        data.edit("last", by: parentB, now: now) { $0.event.startedAt = start }
    }

    func alerts(_ data: HouseholdData, me: MemberID = parentB, preferences: MemberPreferences = .init(),
                lastForegroundAt: Date? = nil, now: Date) -> [String] {
        let alerts = reconcile(events: data.allEvents, settings: .init(),
                               roster: DutyRoster(rota: rotaFrom13Nov, claims: []), pendingChanges: [],
                               corrections: data.feedCorrections(now: now),
                               me: Me(id: me, preferences: preferences, lastForegroundAt: lastForegroundAt), now: now)
        return summary(alerts.filter { $0.mechanism == .notification })
    }

    @Test func withNothingWaitingTheOffDutyPhoneHasOnlyTheBackup() throws {
        let now = at(2026, 11, 14, 2, 20)
        #expect(try phone().feedCorrections(now: now).isEmpty)
        #expect(try alerts(phone(), now: now) == ["backup.notification@06:30"])
    }

    @Test func aStartMovedEarlierAlertsAsIfOnDutyUntilItIsSent() throws {
        var data = try phone()
        let now = at(2026, 11, 14, 2, 20)
        move(&data, to: at(2026, 11, 14, 1, 30), at: now)
        #expect(data.feedCorrections(now: now) == [baby: FeedCorrection(knownStart: two, madeAt: now)])
        #expect(alerts(data, now: now) == ["windowCloses.notification@05:30", "followUp.notification@05:40",
                                           "backup.notification@06:00"])
        let revision = try #require(data.events["last"]?.localRevision)
        data.didUploadEvent("last", sentRevision: revision, systemFields: Data([2]), serverCreatedAt: nil)
        #expect(data.feedCorrections(now: now).isEmpty)
        #expect(data.events["last"]?.feedInICloud == nil)
        #expect(alerts(data, now: now) == ["backup.notification@06:00"])
    }

    @Test func aDeletedFeedCountsTheSame() throws {
        var data = try phone()
        let now = at(2026, 11, 14, 2, 20)
        data.delete("last", by: parentB, now: now)
        #expect(alerts(data, now: now) == ["windowCloses.notification@03:00", "followUp.notification@03:10",
                                           "backup.notification@03:30"])
        // Put back with Undo: both phones count from the same start again.
        data.restore("last", by: parentB, now: now.addingTimeInterval(5))
        #expect(data.feedCorrections(now: now).isEmpty)
    }

    /// With no feed left there is no window to alert about.
    @Test func theOnlyFeedDeletedLeavesNothing() throws {
        var data = HouseholdData()
        data.receiveEvent(try sent(two, id: "last"), systemFields: Data([1]))
        data.delete("last", by: parentB, now: at(2026, 11, 14, 2, 20))
        #expect(data.feedCorrections(now: at(2026, 11, 14, 2, 20)).isEmpty)
    }

    /// The phone on duty would ring at once had it heard; this one gives iCloud a minute first.
    @Test func anAlertMovedIntoThePastGoesOffAMinuteAfterTheChange() throws {
        var data = try phone()
        let made = at(2026, 11, 14, 5, 35)
        move(&data, to: at(2026, 11, 14, 1, 30), at: made)
        #expect(alerts(data, now: made) == ["windowCloses.notification@05:36", "followUp.notification@05:40",
                                            "backup.notification@06:00"])
        // A later run keeps its time, and once it has gone off it isn't set again.
        #expect(alerts(data, now: made.addingTimeInterval(30)).first == "windowCloses.notification@05:36")
        #expect(alerts(data, now: made.addingTimeInterval(90)) == ["followUp.notification@05:40", "backup.notification@06:00"])
    }

    @Test func onlyTheStrongestPassedAlertGoesOff() throws {
        var data = try phone()
        let made = at(2026, 11, 14, 5, 45)
        move(&data, to: at(2026, 11, 14, 1, 30), at: made)
        #expect(alerts(data, now: made) == ["followUp.notification@05:46", "backup.notification@06:00"])
        // With the backup past too, it alone goes off (`catchUpAlerts`).
        var earlier = try phone()
        move(&earlier, to: at(2026, 11, 14, 1), at: made)
        #expect(alerts(earlier, now: made).isEmpty)
    }

    /// The phone on duty has rung for the later start already: nothing past is rung again here.
    @Test func nothingIsCaughtUpOnceThePhoneOnDutyHasRung() throws {
        var data = try phone()
        let made = at(2026, 11, 14, 6, 5)
        move(&data, to: at(2026, 11, 14, 1, 58), at: made)
        #expect(alerts(data, now: made) == ["followUp.notification@06:08", "backup.notification@06:28"])
    }

    @Test func aLaterNoteKeepsTheTimeOfTheChange() throws {
        var data = try phone()
        let made = at(2026, 11, 14, 5, 35)
        move(&data, to: at(2026, 11, 14, 1, 30), at: made)
        data.edit("last", by: parentB, now: made.addingTimeInterval(40)) { $0.payload?.note = "A note" }
        #expect(data.feedCorrections(now: made.addingTimeInterval(45))[baby]?.madeAt == made)
    }

    @Test func otherChangesAlertAsBefore() throws {
        let now = at(2026, 11, 14, 2, 20)
        var later = try phone()
        move(&later, to: at(2026, 11, 14, 2, 10), at: now)
        #expect(later.feedCorrections(now: now).isEmpty)
        var seconds = try phone()
        move(&seconds, to: two.addingTimeInterval(-40), at: now)
        #expect(seconds.feedCorrections(now: now).isEmpty)
        var older = try phone()
        older.edit("first", by: parentB, now: now) { $0.event.startedAt = at(2026, 11, 13, 22) }
        #expect(older.feedCorrections(now: now).isEmpty)
        var noted = try phone()
        noted.edit("last", by: parentB, now: now) { $0.payload?.note = "A note" }
        #expect(noted.feedCorrections(now: now).isEmpty)
        // A newer feed, sent or not, is the last feed now.
        var newer = try phone()
        move(&newer, to: at(2026, 11, 14, 1, 30), at: now)
        newer.startFeed(id: "new", babyID: baby, side: .left, by: parentB, timeZoneID: "Europe/London", now: at(2026, 11, 14, 4))
        #expect(newer.feedCorrections(now: at(2026, 11, 14, 4, 1)).isEmpty)
    }

    /// The phone on duty, and every phone by day, already alerts in its own style.
    @Test func aPhoneThatAlertsAnywayIsUnchanged() throws {
        var data = try phone()
        let now = at(2026, 11, 14, 2, 20)
        move(&data, to: at(2026, 11, 14, 1, 30), at: now)
        #expect(alerts(data, me: parentA, now: now) == ["windowCloses.notification@05:30", "followUp.notification@05:40",
                                                        "backup.notification@06:00"])
        // On duty, a close moved into the past is left to `catchUpAlerts`, five seconds later.
        var late = try phone()
        move(&late, to: at(2026, 11, 14, 1, 30), at: at(2026, 11, 14, 5, 35))
        #expect(alerts(late, me: parentA, now: at(2026, 11, 14, 5, 35)) == ["followUp.notification@05:40", "backup.notification@06:00"])
    }

    /// A new feed corrected before it was sent: within its undo window it can't have gone out.
    /// After it, it may have, with the answer lost, so the first start counts.
    @Test func aNewFeedCountsOnlyOnceItMayHaveGoneOut() throws {
        let start = at(2026, 11, 14, 4)
        var data = try phone()
        data.startFeed(id: "new", babyID: baby, side: .left, by: parentB, timeZoneID: "Europe/London", now: start)
        var atOnce = data
        atOnce.edit("new", by: parentB, now: start.addingTimeInterval(5)) { $0.event.startedAt = at(2026, 11, 14, 3, 40) }
        #expect(atOnce.feedCorrections(now: start.addingTimeInterval(6)).isEmpty)
        data.edit("new", by: parentB, now: start.addingTimeInterval(60)) { $0.event.startedAt = at(2026, 11, 14, 3, 40) }
        #expect(data.feedCorrections(now: start.addingTimeInterval(61))[baby]?.knownStart == start)
    }

    /// Moved twice while the first move may be on its way: the latest start iCloud may hold counts.
    @Test func twoMovesKeepTheLatestStart() throws {
        var data = try phone()
        let now = at(2026, 11, 14, 2, 20)
        move(&data, to: at(2026, 11, 14, 1), at: now)
        let revision = try #require(data.events["last"]?.localRevision)
        move(&data, to: at(2026, 11, 14, 0, 30), at: now.addingTimeInterval(60))
        #expect(data.feedCorrections(now: now.addingTimeInterval(61))[baby]
                == FeedCorrection(knownStart: two, madeAt: now.addingTimeInterval(60)))
        data.didUploadEvent("last", sentRevision: revision, systemFields: Data([2]), serverCreatedAt: nil)
        #expect(data.feedCorrections(now: now.addingTimeInterval(62))[baby] != nil)
    }

    /// iCloud's copy arrives while the change waits: what it says is what the other phone has.
    @Test func aMergeTakesWhatICloudHolds() throws {
        var data = try phone()
        let now = at(2026, 11, 14, 2, 20)
        move(&data, to: at(2026, 11, 14, 1, 30), at: now)
        var server = try sent(at(2026, 11, 14, 1, 50), id: "last")
        server.savedStart = SavedStart(start: server.startedAt, at: at(2026, 11, 14, 2, 10))
        data.receiveEvent(server, systemFields: Data([2]))
        #expect(data.events["last"]?.event.startedAt == at(2026, 11, 14, 1, 30))
        #expect(data.feedCorrections(now: now)[baby] == FeedCorrection(knownStart: at(2026, 11, 14, 1, 50), madeAt: now))
    }

    @Test func itIsKeptInTheFileAndAnOlderFileStillReads() throws {
        var data = try phone()
        let now = at(2026, 11, 14, 2, 20)
        move(&data, to: at(2026, 11, 14, 1, 30), at: now)
        let file = try JSONEncoder().encode(data)
        let read = try JSONDecoder().decode(HouseholdData.self, from: file)
        #expect(read.feedCorrections(now: now) == data.feedCorrections(now: now))
        let older = String(decoding: file, as: UTF8.self).replacingOccurrences(of: "\"feedInICloud\"", with: "\"notYetKnown\"")
        let fromOlder = try JSONDecoder().decode(HouseholdData.self, from: Data(older.utf8))
        #expect(fromOlder.events.count == 2)
        #expect(fromOlder.feedCorrections(now: now).isEmpty)
    }

    /// A phone clock set back after the change: the alerts to come stay where they are, at each run.
    @Test func aClockSetBackPutsNothingOff() throws {
        var data = try phone()
        move(&data, to: at(2026, 11, 14, 1, 30), at: at(2026, 11, 14, 5, 55))
        for second in [0, 30, 80] {
            #expect(alerts(data, now: at(2026, 11, 14, 5, 35).addingTimeInterval(Double(second)))
                    == ["followUp.notification@05:40", "backup.notification@06:00"])
        }
    }

    // Codex's review, 11 Dec 2026.

    /// 1: a follow-up moved into the backup's minute would push the loud backup to the next one.
    @Test func theBackupNeverWaitsForAMovedAlert() throws {
        var data = HouseholdData()
        data.receiveEvent(try sent(at(2026, 11, 14, 1, 30, 45), id: "first"), systemFields: Data([1]))
        data.receiveEvent(try sent(at(2026, 11, 14, 2, 10, 45), id: "last"), systemFields: Data([1]))
        let now = at(2026, 11, 14, 5, 59, 20)
        data.delete("last", by: parentB, now: now)
        let alerts = reconcile(events: data.allEvents, settings: .init(), roster: DutyRoster(rota: rotaFrom13Nov, claims: []),
                               pendingChanges: [], corrections: data.feedCorrections(now: now), me: Me(id: parentB), now: now)
        #expect(summary(alerts) == ["backup.alarm@06:00:45", "backup.notification@06:00:45"])
    }

    /// 2: an alert still to come when the change was made keeps its own time.
    @Test func anAlertStillToComeIsNotHeldBack() throws {
        var data = try phone()
        let now = at(2026, 11, 14, 5, 29, 50)
        move(&data, to: at(2026, 11, 14, 1, 30), at: now)
        #expect(alerts(data, now: now).first == "windowCloses.notification@05:30")
        // 5: so one that has gone off is never set again, whatever else changes.
        #expect(alerts(data, now: at(2026, 11, 14, 5, 30, 10)).first == "followUp.notification@05:40")
    }

    /// 4: a change to an older feed afterwards doesn't start the minute again.
    @Test func anOlderFeedsChangeRingsNothingAgain() throws {
        var data = try phone()
        data.receiveEvent(try sent(at(2026, 11, 14, 1, 50), id: "older"), systemFields: Data([1]))
        let made = at(2026, 11, 14, 5, 35)
        data.edit("older", by: parentB, now: made.addingTimeInterval(-60)) { $0.event.startedAt = at(2026, 11, 14, 1, 15) }
        move(&data, to: at(2026, 11, 14, 1, 30), at: made)
        #expect(data.feedCorrections(now: made)[baby]?.madeAt == made)
        data.delete("older", by: parentB, now: made.addingTimeInterval(80))
        #expect(data.feedCorrections(now: made.addingTimeInterval(80))[baby]?.madeAt == made)
        #expect(alerts(data, now: made.addingTimeInterval(80)) == ["followUp.notification@05:40", "backup.notification@06:00"])
    }

    /// 7: iCloud took the correction, and only a note written since then waits.
    @Test func aNoteWrittenDuringTheSendEndsTheRule() throws {
        var data = try phone()
        let now = at(2026, 11, 14, 5, 20)
        let corrected = at(2026, 11, 14, 1, 30)
        move(&data, to: corrected, at: now)
        let revision = try #require(data.events["last"]?.localRevision)
        data.edit("last", by: parentB, now: now.addingTimeInterval(3)) { $0.payload?.note = "A note" }
        data.didUploadEvent("last", sentRevision: revision, systemFields: Data([2]), serverCreatedAt: nil,
                            savedStart: SavedStart(start: corrected, at: now.addingTimeInterval(5)))
        #expect(data.events["last"]?.needsUpload == true)
        #expect(data.feedCorrections(now: now.addingTimeInterval(6)).isEmpty)
        // Deleted while the send was on its way: iCloud holds a live feed at the corrected time.
        var deleted = try phone()
        move(&deleted, to: corrected, at: now)
        let sentRevision = try #require(deleted.events["last"]?.localRevision)
        deleted.delete("last", by: parentB, now: now.addingTimeInterval(3))
        deleted.didUploadEvent("last", sentRevision: sentRevision, systemFields: Data([2]), serverCreatedAt: nil,
                               savedStart: SavedStart(start: corrected, at: now.addingTimeInterval(5)))
        #expect(deleted.feedCorrections(now: now.addingTimeInterval(6))[baby]?.knownStart == corrected)
    }

    /// 8: a merge that makes a correction is in the file before any alert is set from it.
    @Test func aMergeThatMakesACorrectionIsSavedAtOnce() throws {
        var data = HouseholdData()
        let first = at(2026, 11, 14, 1, 30, 30)
        data.receiveEvent(try sent(first, id: "last"), systemFields: Data([1]))
        let now = at(2026, 11, 14, 5, 25)
        move(&data, to: at(2026, 11, 14, 1, 30), at: now)
        #expect(data.feedCorrections(now: now).isEmpty)
        let before = data
        var server = try sent(two, id: "last")
        server.savedStart = SavedStart(start: two, at: at(2026, 11, 14, 5, 10))
        data.receiveEvent(server, systemFields: Data([2]))
        #expect(data.feedCorrections(now: now)[baby]?.knownStart == two)
        #expect(data.mustBeSavedAtOnce(after: before))
        #expect(!data.mustBeSavedAtOnce(after: data))
    }

    // Codex's second review.

    /// 2: the watch's tap waited for the phone: the minute starts when it arrives, not at the tap.
    @Test func aLateWatchTapStillRings() throws {
        var data = HouseholdData()
        data.receiveEvent(try sent(at(2026, 11, 14, 1, 20), id: "first"), systemFields: Data([1]))
        data.receiveEvent(try sent(two, id: "last"), systemFields: Data([1]))
        let before = data
        data.delete("last", by: parentB, now: at(2026, 11, 14, 5, 30))
        let arrived = at(2026, 11, 14, 5, 32)
        #expect(alerts(data, now: arrived) == ["backup.notification@05:50"])
        data.correctionsArrived(since: before, now: arrived)
        #expect(alerts(data, now: arrived) == ["followUp.notification@05:33", "backup.notification@05:50"])
        // A later tap that corrects nothing leaves it alone.
        let after = data
        data.correctionsArrived(since: after, now: arrived.addingTimeInterval(30))
        #expect(data == after)
    }

    /// 3: an alert due as the change is saved would pass before it is set.
    @Test func anAlertDueAtOnceIsNotLost() throws {
        var data = try phone()
        let made = at(2026, 11, 14, 5, 29, 59)
        move(&data, to: at(2026, 11, 14, 1, 30), at: made)
        #expect(alerts(data, now: made.addingTimeInterval(1.5)).first == "windowCloses.notification@05:30:59")
    }

    /// 5: the corrected start then moved a little later: what has gone off is not rung again.
    @Test func aSecondMoveLaterRingsNothingAgain() throws {
        var data = try phone()
        let made = at(2026, 11, 14, 5, 35)
        move(&data, to: at(2026, 11, 14, 1, 20), at: made)
        #expect(alerts(data, now: made).first == "followUp.notification@05:36")
        let later = made.addingTimeInterval(120)
        move(&data, to: at(2026, 11, 14, 1, 25), at: later)
        #expect(data.feedCorrections(now: later)[baby]?.madeAt == made)
        #expect(alerts(data, now: later) == ["backup.notification@05:55"])
    }

    /// 7: once sent, that is in the file too before the alarm is taken off.
    @Test func theEndOfACorrectionIsSavedAtOnce() throws {
        var data = try phone()
        move(&data, to: at(2026, 11, 14, 1, 30), at: at(2026, 11, 14, 5, 20))
        let before = data
        let revision = try #require(data.events["last"]?.localRevision)
        data.didUploadEvent("last", sentRevision: revision, systemFields: Data([2]), serverCreatedAt: nil)
        #expect(data.mustBeSavedAtOnce(after: before))
    }

    /// 11: Home speaks only when this phone would otherwise stay silent, after the first minute.
    @Test func homeSaysSoOnlyWhenItChangesThisPhone() throws {
        var data = try phone()
        data.putSetting(rotaFrom13Nov, key: SettingKey.rota, now: at(2026, 11, 13, 12))
        let now = at(2026, 11, 14, 2, 20)
        #expect(!data.correctionRings(babyID: baby, me: parentB, now: now))
        move(&data, to: at(2026, 11, 14, 1, 30), at: now)
        #expect(!data.correctionRings(babyID: baby, me: parentB, now: now.addingTimeInterval(30)))
        #expect(data.correctionRings(babyID: baby, me: parentB, now: now.addingTimeInterval(60)))
        #expect(!data.correctionRings(babyID: baby, me: parentA, now: now.addingTimeInterval(60)))
        // Nothing left but the backup, which rings on both phones anyway.
        #expect(!data.correctionRings(babyID: baby, me: parentB, now: at(2026, 11, 14, 5, 41)))
        var off = data
        off.updateHouseholdSettings(by: parentA, now: now) { $0.window.alertsEnabled = false }
        #expect(!off.correctionRings(babyID: baby, me: parentB, now: now.addingTimeInterval(60)))
        // A close that falls in the day rings on both phones.
        var day = try phone()
        day.putSetting(rotaFrom13Nov, key: SettingKey.rota, now: at(2026, 11, 13, 12))
        day.receiveEvent(try sent(at(2026, 11, 14, 4), id: "later"), systemFields: Data([1]))
        day.edit("later", by: parentB, now: at(2026, 11, 14, 4, 30)) { $0.event.startedAt = at(2026, 11, 14, 3, 30) }
        #expect(!day.correctionRings(babyID: baby, me: parentB, now: at(2026, 11, 14, 4, 40)))
    }

    /// The parent is sleeping in: the change still brings the close to this phone.
    @Test func aLieInDoesNotHideIt() throws {
        var data = try phone()
        let lieIn = MemberPreferences(lieInUntil: time("09:00"))
        data.edit("last", by: parentB, now: at(2026, 11, 14, 4)) { $0.event.startedAt = at(2026, 11, 14, 3, 30) }
        #expect(data.feedCorrections(now: at(2026, 11, 14, 4)).isEmpty)
        var early = HouseholdData()
        early.receiveEvent(try sent(at(2026, 11, 14, 3), id: "first"), systemFields: Data([1]))
        early.receiveEvent(try sent(at(2026, 11, 14, 4), id: "last"), systemFields: Data([1]))
        let now = at(2026, 11, 14, 4, 30)
        #expect(alerts(early, preferences: lieIn, lastForegroundAt: now, now: now) == ["backup.notification@08:30"])
        early.delete("last", by: parentB, now: now)
        #expect(alerts(early, preferences: lieIn, lastForegroundAt: now, now: now)
                == ["windowCloses.notification@07:00", "followUp.notification@07:10", "backup.notification@07:30"])
    }
}
