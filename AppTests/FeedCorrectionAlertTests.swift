import FeedingCore
import Foundation
import Testing
@testable import FeedingDev

/// The last feed corrected with no signal by the parent who is not on duty: the app's own plan of
/// alerts uses the rule (`FeedCorrection`, `docs/planning/25-sync-fixes.md`). Made-up times.
@Suite("Alerts while a correction waits to be sent")
struct FeedCorrectionAlertTests {
    /// 2:00 in London on 14 Nov 2026 (UTC in November), a night that began on the 13th.
    let last = Date(timeIntervalSince1970: 1_794_621_600)
    let me: MemberID = "parent-b"

    /// The other parent is on that night; a feed at 23:00 and one at 2:00, both in iCloud.
    func household() throws -> HouseholdData {
        var data = HouseholdData()
        let night = try #require(PlainDate("2026-11-13"))
        data.putSetting(Rota(startDate: night, firstOnDuty: "parent-a", secondOnDuty: me), key: SettingKey.rota, now: last)
        for (id, start) in [("first", last.addingTimeInterval(-3 * 3600)), ("last", last)] {
            let event = Event(id: id, babyID: "baby", kind: .feed, startedAt: start, timeZoneID: "Europe/London",
                              loggedBy: "parent-a", createdAt: start, modifiedAt: start,
                              payload: try PayloadCoder.encode(EventPayload(feed: FeedDetails())), serverCreatedAt: start)
            data.receiveEvent(event, systemFields: Data([1]))
        }
        return data
    }

    func purposes(_ data: HouseholdData, now: Date) -> Set<DesiredAlert.Purpose> {
        Set(Reconciler.alerts(for: data, member: me, preferences: MemberPreferences(), lastForegroundAt: nil, now: now)
            .desired.map(\.purpose))
    }

    @Test func theOffDutyPhoneRingsUntilTheCorrectionIsSent() throws {
        var data = try household()
        let now = last.addingTimeInterval(1200)
        #expect(purposes(data, now: now) == [.backup])
        data.edit("last", by: me, now: now) { $0.event.startedAt = last.addingTimeInterval(-1800) }
        #expect(purposes(data, now: now) == [.windowCloses, .followUp, .backup])
        let revision = try #require(data.events["last"]?.localRevision)
        data.didUploadEvent("last", sentRevision: revision, systemFields: Data([2]), serverCreatedAt: nil)
        #expect(purposes(data, now: now) == [.backup])
    }

    /// The change is in the file before the alerts are set from it, with what iCloud still holds.
    @Test func theCorrectionIsSavedAtOnce() throws {
        let before = try household()
        var after = before
        after.delete("last", by: me, now: last.addingTimeInterval(1200))
        #expect(after.mustBeSavedAtOnce(after: before))
        #expect(after.events["last"]?.feedInICloud?.start == last)
    }
}
