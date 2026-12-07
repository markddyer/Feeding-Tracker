import FeedingCore
import Foundation
import Testing
@testable import FeedingDev

/// The household file written off the main thread (`docs/planning/24-faster-screens.md`, part 4),
/// with the fixes from Codex's review of it: a change the alarms read is in the file before the
/// change returns, the widgets hear of the saves in order, and Siri's actions wait for the file.
@Suite("The background save")
@MainActor
struct BackgroundSaveTests {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("background-save-\(UUID().uuidString)")
    let me: MemberID = "parent-a"
    let baby = "baby-1"
    let zone = "Europe/London"
    let now = Date(timeIntervalSince1970: 1_795_000_000)

    func makeStore() throws -> (store: HouseholdStore, file: URL) {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("household.json")
        return (HouseholdStore(fileURL: file, alarmsSet: { false }), file)
    }

    func inFile(_ file: URL) -> HouseholdData? { (try? HouseholdFile.load(from: file)) ?? nil }

    func logNappy(_ store: HouseholdStore, at time: Date) {
        store.change {
            $0.add(kind: .nappy, babyID: baby, startedAt: time, payload: EventPayload(nappy: NappyDetails(wee: true, poo: false)),
                   by: me, timeZoneID: zone, now: time)
        }
    }

    /// Stop · discard, with the phone offline: if the app stopped straight after, the file must
    /// not still hold the feed, or the alarms set from it at the next launch would come later.
    @Test func aDiscardedFeedIsInTheFileBeforeAnythingHearsOfIt() throws {
        let (store, file) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = store.change { $0.startFeed(babyID: baby, side: .left, by: me, timeZoneID: zone, now: now) }
        store.change { $0.endUndoWindows() }
        store.waitForSaves()
        #expect(inFile(file)?.events[id]?.event.isLiveFeed == true)
        // Background writes now wait for the test: only a write made at once reaches the file.
        store.holdBackgroundWritesForTests()
        defer { store.releaseBackgroundWritesForTests() }

        var liveWhenHeard: [Bool] = []
        store.onLocalChange = { liveWhenHeard.append(inFile(file)?.events[id]?.event.isLiveFeed == true) }
        store.change { $0.discardFeed(id, by: me, now: now.addingTimeInterval(60)) }
        #expect(liveWhenHeard == [false])
        // Read straight after, with no wait: the file holds the discard.
        #expect(inFile(file)?.events[id]?.event.isLiveFeed != true)
        #expect(inFile(file)?.events.isEmpty == false)
    }

    @Test func aNewFeedAndOneMovedEarlierAreInTheFileAtOnce() throws {
        let (store, file) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        store.holdBackgroundWritesForTests()
        defer { store.releaseBackgroundWritesForTests() }
        // A new feed: a lost first feed would leave no alarm (Codex's second review).
        let id = store.change { $0.startFeed(babyID: baby, side: .left, by: me, timeZoneID: zone, now: now) }
        #expect(inFile(file)?.events[id]?.event.isLiveFeed == true)
        let earlier = now.addingTimeInterval(-1800)
        store.change { $0.edit(id, by: me, now: now) { $0.event.startedAt = earlier } }
        #expect(inFile(file)?.events[id]?.event.startedAt == earlier)
    }

    /// A nappy goes on the writer's thread; `saved()` returns once the file holds it.
    @Test func aNappyIsWrittenInTheBackgroundAndSavedWaitsForIt() async throws {
        let (store, file) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        store.holdBackgroundWritesForTests()
        for minute in 0..<5 { logNappy(store, at: now.addingTimeInterval(Double(minute) * 60)) }
        // Not yet: the nappies wait for the writer's thread.
        #expect(inFile(file) == nil)
        // Once they start, each takes 0.3 s: `saved()` must wait for them.
        store.slowBackgroundWritesForTests(by: 0.3)
        store.releaseBackgroundWritesForTests()
        await store.saved()
        #expect(inFile(file) == store.data)
        #expect(store.data.events.count == 5)
    }

    /// An older write's answer reaches the main thread after a newer change written at once: the
    /// widgets are told only of the newer one, and never of the older one after it.
    @Test func theWidgetsHearOfTheNewestSaveLast() async throws {
        let (store, file) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        var heard: [HouseholdData] = []
        store.onSaved = { heard.append($0) }
        store.slowBackgroundWritesForTests(by: 0.2)
        logNappy(store, at: now)
        // Written at once (a setting), while the nappy's answer still waits for the main thread.
        let (_, saved) = store.changeChecked { $0.putSetting(["Vitamin D", "Iron"], key: SettingKey.medicines, now: now) }
        #expect(saved)
        await store.saved()
        // Let the older write's answer reach the main thread.
        try await Task.sleep(for: .milliseconds(200))
        #expect(heard.last == store.data)
        #expect(heard.count == 1)
        #expect(inFile(file) == store.data)
        // A later background save is still heard of.
        logNappy(store, at: now.addingTimeInterval(60))
        await store.saved()
        try await Task.sleep(for: .milliseconds(200))
        #expect(heard.count == 2)
        #expect(heard.last == store.data)
    }

    /// A background write that fails says so, unless a newer save has reached the file since.
    @Test func anOldFailedWriteSaysNothingOnceANewerOneWorked() async throws {
        let (store, _) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        // The folder goes, so the nappy's write fails, as on a full phone.
        try FileManager.default.removeItem(at: folder)
        logNappy(store, at: now)
        store.waitForSaves()
        // The folder is back before the failed write's answer reaches the main thread, and a
        // setting is written at once: the file now holds everything.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let (_, saved) = store.changeChecked { $0.putSetting(["Vitamin D", "Iron"], key: SettingKey.medicines, now: now) }
        #expect(saved)
        try await Task.sleep(for: .milliseconds(200))
        #expect(store.problem == nil)

        // The newest write fails: that is shown.
        try FileManager.default.removeItem(at: folder)
        logNappy(store, at: now.addingTimeInterval(60))
        await store.saved()
        try await Task.sleep(for: .milliseconds(200))
        #expect(store.problem != nil)

        // A newer background write works: the message goes, as the file holds everything.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        logNappy(store, at: now.addingTimeInterval(120))
        await store.saved()
        try await Task.sleep(for: .milliseconds(200))
        #expect(store.problem == nil)
    }

    /// Two background writes, both answers waiting for the main thread: the first failed, the
    /// second worked. The second's answer comes last, so no message stays (Codex's third review).
    @Test func aFailureFollowedByABackgroundWriteThatWorkedLeavesNoMessage() async throws {
        let (store, file) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.removeItem(at: folder)
        logNappy(store, at: now)
        store.waitForSaves()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        logNappy(store, at: now.addingTimeInterval(60))
        store.waitForSaves()
        // Both answers now reach the main thread, in order.
        try await Task.sleep(for: .milliseconds(200))
        #expect(store.problem == nil)
        #expect(inFile(file) == store.data)
    }

    /// A change the alarms read that can't be written stays (a feed is never held back), and the
    /// parents are told.
    @Test func aChangeWrittenAtOnceThatFailsStaysAndSaysSo() {
        // No such folder, so the write fails, as on a full phone.
        let store = HouseholdStore(fileURL: folder.appendingPathComponent("missing/household.json"), alarmsSet: { false })
        #expect(store.problem == nil)
        store.change { $0.putSetting(["Vitamin D"], key: SettingKey.medicines, now: now) }
        #expect(store.data.medicines == ["Vitamin D"])
        #expect(store.problem != nil)
    }
}
