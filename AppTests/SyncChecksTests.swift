import CloudKit
import FeedingCore
import Foundation
import Testing
@testable import FeedingDev

/// The weak points in sync found on 11 Dec 2026 (`docs/planning/25-sync-fixes.md`).
@Suite("Looking for the other phone's changes")
@MainActor
struct SyncChecksTests {
    let now = Date(timeIntervalSince1970: 1_797_000_000)

    /// Seconds from now, on a clock no parent can set back.
    func due(lastTry: Int?, fetchRunning: Bool = false, notBefore: Int? = nil) -> Bool {
        let now = ContinuousClock.now
        return HouseholdSync.checkIsDue(lastTry: lastTry.map { now + .seconds($0) }, fetchRunning: fetchRunning,
                                        notBefore: notBefore.map { now + .seconds($0) }, now: now)
    }

    @Test func anOpenAppLooksEveryMinute() {
        #expect(due(lastTry: nil))
        #expect(!due(lastTry: -45))
        #expect(due(lastTry: -60))
        #expect(!due(lastTry: -90, fetchRunning: true))
    }

    @Test func itWaitsAsLongAsICloudAsks() {
        #expect(!due(lastTry: -90, notBefore: 30))
        #expect(due(lastTry: -90, notBefore: -1))
    }

    /// The phone that joined looked in its own iCloud first, and stopped there if that failed.
    @Test func theHouseholdsOwnDatabaseComesFirst() {
        #expect(HouseholdSync.fetchOrder(household: .shared) == [.shared, .private])
        #expect(HouseholdSync.fetchOrder(household: .private) == [.private, .shared])
        #expect(HouseholdSync.fetchOrder(household: nil) == [.private, .shared])
        // The check every minute reads only the household's; with none known, both.
        #expect(HouseholdSync.fetchOrder(household: .shared, onlyHousehold: true) == [.shared])
        #expect(HouseholdSync.fetchOrder(household: .private, onlyHousehold: true) == [.private])
        #expect(HouseholdSync.fetchOrder(household: nil, onlyHousehold: true) == [.private, .shared])
    }

    @Test func aStoppedSaveIsNotARefusedOne() {
        for code: CKError.Code in [.operationCancelled, .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable,
                                   .requestRateLimited, .notAuthenticated, .accountTemporarilyUnavailable] {
            #expect(HouseholdSync.engineTriesAgain(code))
        }
        for code: CKError.Code in [.invalidArguments, .permissionFailure, .serverRejectedRequest, .limitExceeded] {
            #expect(!HouseholdSync.engineTriesAgain(code))
        }
        #expect(HouseholdSync.wasStopped(CKError(.operationCancelled)))
        #expect(HouseholdSync.wasStopped(CancellationError()))
        #expect(!HouseholdSync.wasStopped(CKError(.networkFailure)))
    }

    @Test func aMinutesCheckSpeaksOnlyOfWhatAParentCanFix() {
        #expect(HouseholdSync.parentCanHelp(CKError(.networkUnavailable)))
        #expect(HouseholdSync.parentCanHelp(CKError(.notAuthenticated)))
        #expect(!HouseholdSync.parentCanHelp(CKError(.serviceUnavailable)))
        #expect(!HouseholdSync.parentCanHelp(CKError(.requestRateLimited)))
    }

    /// The real app's log: numbers only, whatever the error carries.
    @Test func theLogsWordsHoldNothingFromTheEntry() {
        let record = CKRecord(recordType: "Event", recordID: CKRecord.ID(recordName: "feed-1"))
        record["startedAt"] = now
        let clash = CKError(_nsError: NSError(domain: CKErrorDomain, code: CKError.Code.serverRecordChanged.rawValue, userInfo: [
            CKRecordChangedErrorServerRecordKey: record, NSLocalizedDescriptionKey: "feed-1 changed", CKErrorRetryAfterKey: 30.0,
        ]))
        #expect(SyncLog.words(clash) == "iCloud error 14, wait 30 s")
        let partial = CKError(_nsError: NSError(domain: CKErrorDomain, code: CKError.Code.partialFailure.rawValue, userInfo: [
            CKPartialErrorsByItemIDKey: [record.recordID: CKError(.zoneBusy) as NSError],
        ]))
        #expect(SyncLog.words(partial) == "iCloud error 2 [23]")
        #expect(SyncLog.words(NSError(domain: NSURLErrorDomain, code: -1009, userInfo: [NSLocalizedDescriptionKey: "x"])) == "NSURLErrorDomain -1009")
        #expect(SyncLog.words(CancellationError()) == "stopped")
    }

    /// A fetch moves the sync engine's place each time; that must not set the alarms again.
    @Test func keepingTheEnginesPlaceSetsNothingElseGoing() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("place-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let store = HouseholdStore(fileURL: file, alarmsSet: { false })
        var changes = 0
        store.onDataChange = { changes += 1 }
        store.keepSyncState(Data([1]), for: "private")
        store.keepSyncState(Data([1]), for: "private")
        #expect(changes == 0)
        #expect(store.data.syncState["private"] == Data([1]))
        store.waitForSaves()
        #expect((try? HouseholdFile.load(from: file))??.syncState["private"] == Data([1]))
    }

    /// iCloud's time is on a record only once iCloud has saved it.
    @Test func aRecordNotYetSavedHasNoSaveTime() {
        let record = CKRecord(recordType: "Event", recordID: CKRecord.ID(recordName: "feed-1"))
        record["startedAt"] = now
        #expect(RecordMapping.savedStart(of: record) == nil)
    }

    /// Found on 11 Dec 2026: Home showed an earlier start than History for the same feed.
    @Test func homeShowsTheStartHistoryShows() throws {
        var data = HouseholdData()
        let id = data.startFeed(babyID: "baby-1", side: nil, bottle: .formula, by: "parent-b", timeZoneID: "Europe/London", now: now)
        data.didUploadEvent(id, sentRevision: 1, systemFields: Data([1]), serverCreatedAt: now,
                            savedStart: SavedStart(start: now, at: now))
        let moved = now.addingTimeInterval(30 * 60)
        data.edit(id, by: "parent-b", now: now.addingTimeInterval(40 * 60)) { $0.event.startedAt = moved }
        let revision = try #require(data.events[id]?.localRevision)
        data.didUploadEvent(id, sentRevision: revision, systemFields: Data([2]), serverCreatedAt: now,
                            savedStart: SavedStart(start: moved, at: now.addingTimeInterval(40 * 60)))
        let facts = HomeFacts(data: data, babyID: "baby-1", me: "parent-a", names: [:], now: now.addingTimeInterval(64 * 60))
        #expect(facts.lastFeedStart == moved)
    }
}
