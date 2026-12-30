import CloudKit
import FeedingCore
import Foundation
import Observation
import UIKit

/// Keeps the household store in step with iCloud, as plan v1 "Data and sync" says:
/// - Parent A owns a Household zone in their private database and shares the whole zone.
/// - Parent B accepts and syncs from the shared database, writing with the shared zone ID.
/// - One CKSyncEngine per database. A push triggers an explicit fetch; going to the background
///   ends the undo window and sends straight away inside a background task.
/// - A save clash merges field by field (`HouseholdData.receiveEvent`).
/// - Nothing is ever deleted automatically: not zones, and not local data when iCloud goes quiet.
///
/// Proven on two real phones in Phase 0, spike 2 (14 Nov 2026).
@MainActor
@Observable
final class HouseholdSync {
    static let zoneName = "Household"

    enum Role: Equatable {
        case notSetUp
        /// This phone's iCloud owns the household and shares it.
        case owner
        /// This phone joined a household shared by `ownerName`.
        case member(ownerName: String)
    }

    private(set) var role: Role = .notSetUp
    private(set) var accountStatus = "checking"
    /// Nil until checked. False means no iCloud on this phone, so nothing syncs.
    private(set) var accountAvailable: Bool?
    /// This parent's ID: their iCloud user record name.
    private(set) var memberID: MemberID?
    private(set) var lastFetchAt: Date?
    /// As `lastFetchAt`, without the checks every minute that brought nothing: what the AI cards
    /// look again after, so an app left open doesn't ask for them every minute.
    private(set) var lastNewsAt: Date?
    /// When a fetch from the household's database last finished, not when a batch arrived: the
    /// "who did what" page's "Checked with iCloud" (design 1D; Codex review of the plan, 9).
    private(set) var lastCompletedFetchAt: Date?
    /// The household zone's part of the latest fetch failed: the page shows its banner, and the
    /// time above stays where it was (Codex review of the build, 21 Nov 2026).
    private(set) var householdFetchFailed = false
    private var householdZoneFailedThisFetch = false
    private(set) var lastSendAt: Date?
    /// Something the parents need to know, such as the household being removed.
    private(set) var problem: String?
    /// The last error in full, for the Tests screen in Feeding Dev. Never shown on the home screen.
    private(set) var errorDetail: String?
    private(set) var busy = false

    let container: CKContainer
    private let store: HouseholdStore
    private let privateDelegate: SyncEngineDelegate
    private let sharedDelegate: SyncEngineDelegate
    private let defaults: UserDefaults
    @ObservationIgnored private var privateEngine: CKSyncEngine?
    @ObservationIgnored private var sharedEngine: CKSyncEngine?
    /// The local revision sent for each record, to confirm exactly what iCloud saved.
    @ObservationIgnored private var inFlight: [String: Int] = [:]
    /// Records whose last save clash was answered with a copy older than this phone's own.
    @ObservationIgnored private var olderClashes: Set<String> = []
    /// Records that failed for a reason a retry won't fix. Tried again on the next foreground.
    @ObservationIgnored private var blocked: Set<String> = []
    /// The message a failed send put up, so a later good send can take it down.
    @ObservationIgnored private var sendProblem: String?
    /// The message a failed fetch put up, so a later good fetch can take it down.
    @ObservationIgnored private var fetchProblem: String?
    @ObservationIgnored private var sendsRunning = 0
    /// Fetches of the household's own database under way.
    @ObservationIgnored private var fetchesRunning = 0
    /// When this phone last started to look for the other phone's changes, and until when iCloud
    /// asked to be left alone. Never the phone's own clock, which a parent can set back (Codex
    /// review of the sync fixes, 5).
    @ObservationIgnored private var lastFetchTry: ContinuousClock.Instant?
    @ObservationIgnored private var checkNotBefore: ContinuousClock.Instant?
    @ObservationIgnored private var minuteChecks: Task<Void, Never>?
    /// True while a check every minute runs. Photos neither stop nor start for it
    /// (`quietFetches`), unless it brings something (`quietNews`).
    @ObservationIgnored private var quietCheck = false
    @ObservationIgnored private var quietFetches: Set<CKDatabase.Scope> = []
    @ObservationIgnored private var quietNews = false
    @ObservationIgnored private var undoWindowTask: Task<Void, Never>?
    @ObservationIgnored private var inviteDelegate: InviteSheetDelegate?
    /// The owner's iCloud name from an invite being accepted, until the role is known.
    @ObservationIgnored private var joiningOwner: String?
    /// The owner names of every photos zone the databases have reported, kept on this phone.
    @ObservationIgnored private var photosZoneOwners: Set<String> = []
    /// Called when an engine fetch starts (true) and ends (false), so photo transfers make way.
    /// Not for the check every minute: it is one small request, and stopping for it each time
    /// would keep a long video from ever arriving (Codex review of the sync fixes, 7).
    @ObservationIgnored var onEngineFetch: (@MainActor (Bool) -> Void)?
    /// Called when the engines have sent changes, or the shares changed, so photos may go on.
    @ObservationIgnored var onSent: (@MainActor () -> Void)?
    /// True once this launch has listed the shared database's zones (`learnSharedPhotosZones`).
    @ObservationIgnored private var sharedZonesListed = false
    @ObservationIgnored private var sharedZonesTask: Task<Void, Never>?

    init(store: HouseholdStore) {
        self.store = store
        container = CKContainer(identifier: AppConfig.containerID)
        privateDelegate = SyncEngineDelegate(scope: .private)
        sharedDelegate = SyncEngineDelegate(scope: .shared)
        defaults = UserDefaults(suiteName: AppConfig.appGroupID) ?? .standard
        memberID = defaults.string(forKey: "memberID").map(MemberID.init(rawValue:))
        if let owner = defaults.string(forKey: "householdOwner") {
            role = owner == CKCurrentUserDefaultName ? .owner : .member(ownerName: owner)
        }
        photosZoneOwners = Set(defaults.stringArray(forKey: "photosZoneOwners") ?? [])
    }

    var isStarted: Bool { privateEngine != nil }

    /// Starts both sync engines. Called at launch, also when a push wakes the app.
    func start() {
        guard AppConfig.syncEnabled, privateEngine == nil else { return }
        store.onLocalChange = { [weak self] in self?.scheduleUploads() }
        privateEngine = CKSyncEngine(CKSyncEngine.Configuration(
            database: container.privateCloudDatabase, stateSerialization: savedState(for: .private), delegate: privateDelegate))
        sharedEngine = CKSyncEngine(CKSyncEngine.Configuration(
            database: container.sharedCloudDatabase, stateSerialization: savedState(for: .shared), delegate: sharedDelegate))
        Task { await refreshAccount() }
        scheduleUploads()
    }

    func refreshAccount() async {
        let before = accountStatus
        defer { if accountStatus != before { SyncLog.note("iCloud account: \(accountStatus)") } }
        do {
            let status = try await container.accountStatus()
            accountStatus = switch status {
            case .available: "signed in"
            case .noAccount: "not signed in"
            case .restricted: "restricted"
            case .couldNotDetermine: "could not check"
            case .temporarilyUnavailable: "temporarily unavailable"
            @unknown default: "unknown"
            }
            accountAvailable = status == .available
            if status == .available {
                let id = MemberID(rawValue: try await container.userRecordID().recordName)
                memberID = id
                defaults.set(id.rawValue, forKey: "memberID")
            }
        } catch {
            accountStatus = "error: \(SyncLog.words(error))"
        }
    }

    /// The household share's members as iCloud says now (AI insights, step 2 O2): the owner and
    /// every participant who has accepted, by iCloud user record name. Read fresh each time it is
    /// asked, so an account switch or a share change can't leave an old pair. Nil when it can't be
    /// read (signed out, no household yet, no signal): then nothing is sent to the AI.
    func householdParticipants() async -> Set<MemberID>? {
        guard accountAvailable == true, let me = memberID, let target = writeTarget else { return nil }
        let database = role == .owner ? container.privateCloudDatabase : container.sharedCloudDatabase
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: target.zoneID)
        guard let share = try? await database.record(for: shareID) as? CKShare else { return nil }
        var members: Set<MemberID> = []
        func add(_ identity: CKUserIdentity) {
            guard let name = identity.userRecordID?.recordName else { return }
            members.insert(name == CKCurrentUserDefaultName ? me : MemberID(rawValue: name))
        }
        add(share.owner.userIdentity)
        for participant in share.participants where participant.acceptanceStatus == .accepted {
            add(participant.userIdentity)
        }
        return members
    }

    /// The household's members after a fetch (AI insights; Codex step 4 review, 5): an off, a pause
    /// or a yes taken back on the other phone is on this one before anything is sent. Nil when
    /// the fetch or the members can't be read: then nothing is sent.
    func freshParticipants() async -> Set<MemberID>? {
        // This fetch's own answer, not `lastFetchAt`: another one that ends meanwhile may have read
        // the household before the off (Codex review of the sync fixes, 3).
        guard await fetchNow(), !householdFetchFailed else { return nil }
        return await householdParticipants()
    }

    // MARK: The household

    private var ownZoneID: CKRecordZone.ID {
        CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName)
    }

    /// The database that holds the household: this phone's own when it made it, the shared one
    /// when it joined.
    private var householdScope: CKDatabase.Scope? {
        switch role {
        case .owner: .private
        case .member: .shared
        case .notSetUp: nil
        }
    }

    /// The parent who made the household: the "who did what" page puts them on the left on both
    /// phones (design 2C). Their member ID is their iCloud user record name, which is the shared
    /// zone's owner name on the other phone.
    var householdOwner: MemberID? {
        switch role {
        case .owner: memberID
        case .member(let owner): MemberID(rawValue: owner)
        case .notSetUp: nil
        }
    }

    /// The engine and zone this phone writes to, once it is in a household.
    private var writeTarget: (engine: CKSyncEngine, zoneID: CKRecordZone.ID)? {
        switch role {
        case .owner:
            privateEngine.map { (engine: $0, zoneID: ownZoneID) }
        case .member(let owner):
            sharedEngine.map { (engine: $0, zoneID: CKRecordZone.ID(zoneName: Self.zoneName, ownerName: owner)) }
        case .notSetUp:
            nil
        }
    }

    private func setRole(_ newRole: Role) {
        guard role != newRole else { return }
        role = newRole
        switch newRole {
        case .owner: defaults.set(CKCurrentUserDefaultName, forKey: "householdOwner")
        case .member(let owner): defaults.set(owner, forKey: "householdOwner")
        case .notSetUp: defaults.removeObject(forKey: "householdOwner")
        }
        scheduleUploads()
    }

    /// Parent A: makes the Household zone in this parent's iCloud.
    func createHousehold() async {
        guard let privateEngine, !busy, role == .notSetUp else { return }
        busy = true
        defer { busy = false }
        privateEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: ownZoneID))])
        do {
            try await Self.outsideCallbacks { try await privateEngine.sendChanges() }
        } catch {
            report(error, doing: "set up the household")
        }
    }

    /// Parent A: shares the whole zone and opens Apple's invite sheet.
    func invite() async {
        guard role == .owner, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            presentInviteSheet(try await zoneShare())
        } catch {
            problem = Self.describe(error, doing: "make the invite")
        }
    }

    func createHouseholdAndInvite() async {
        if role == .notSetUp { await createHousehold() }
        await invite()
    }

    /// The zone's one share: fetched if it exists, made if not.
    private func zoneShare() async throws -> CKShare {
        let database = container.privateCloudDatabase
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: ownZoneID)
        if let existing = try? await database.record(for: shareID) as? CKShare {
            return existing
        }
        let share = CKShare(recordZoneID: ownZoneID)
        share[CKShare.SystemFieldKey.title] = "Little Log household"
        share.publicPermission = .none
        guard let saved = try await database.save(share) as? CKShare else { throw CKError(.internalError) }
        return saved
    }

    private func presentInviteSheet(_ share: CKShare) {
        let controller = UICloudSharingController(share: share, container: container)
        controller.availablePermissions = [.allowPrivate, .allowReadWrite]
        let delegate = InviteSheetDelegate(report: { [weak self] message in self?.problem = message },
                                           sharesChanged: { [weak self] in self?.onSent?() })
        inviteDelegate = delegate
        controller.delegate = delegate
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var top = scene?.keyWindow?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        top?.present(controller, animated: true)
    }

    /// Parent B: accepts an invite, from the link or pasted in.
    func accept(_ metadata: CKShare.Metadata) async {
        guard isStarted, let sharedEngine else { return }
        // The role is learnt from the join fetch, so the owner's name comes from the invite.
        joiningOwner = metadata.share.recordID.zoneID.ownerName
        do {
            _ = try await container.accept(metadata)
            let options = fetchOptions(for: .shared)
            try await Self.outsideCallbacks { try await sharedEngine.fetchChanges(options) }
        } catch {
            errorDetail = Self.detail(error, doing: "join")
            problem = "Couldn't join the household: \(error.localizedDescription)"
        }
    }

    func acceptPastedLink(_ text: String) async {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme == "https" else {
            problem = "That isn't an invite link."
            return
        }
        busy = true
        defer { busy = false }
        do {
            await accept(try await container.shareMetadata(for: url))
        } catch {
            problem = "Couldn't read the invite link: \(error.localizedDescription)"
        }
    }

    // MARK: Sending

    /// True while an entry is ready to send and not blocked: photo transfers wait behind it
    /// (journal plan, "Photos never get in the way of feeds").
    var hasEntriesWaitingToSend: Bool {
        let now = Date()
        return store.data.eventsToUpload(now: now).contains { !blocked.contains($0.event.id) }
            || store.data.plainRecordsToUpload().contains { !blocked.contains(RecordMapping.cloudName(of: $0.record)) }
    }

    /// Queues everything that is waiting and past its undo window, then sends it. True when it
    /// started a send.
    @discardableResult
    func scheduleUploads() -> Bool {
        guard let target = writeTarget else { return false }
        let now = Date()
        var changes: [CKSyncEngine.PendingRecordZoneChange] = []
        for stored in store.data.eventsToUpload(now: now) where !blocked.contains(stored.event.id) {
            changes.append(.saveRecord(CKRecord.ID(recordName: stored.event.id, zoneID: target.zoneID)))
        }
        for stored in store.data.plainRecordsToUpload() {
            let name = RecordMapping.cloudName(of: stored.record)
            guard !blocked.contains(name) else { continue }
            changes.append(.saveRecord(CKRecord.ID(recordName: name, zoneID: target.zoneID)))
        }
        let alreadyPending = Set(target.engine.state.pendingRecordZoneChanges)
        let new = changes.filter { !alreadyPending.contains($0) }
        if !new.isEmpty {
            target.engine.state.add(pendingRecordZoneChanges: new)
            Task { await sendNow() }
        }
        // Look again when the next undo window ends.
        let nextWindowEnd = store.data.events.values
            .compactMap { $0.needsUpload ? $0.uploadNotBefore : nil }
            .filter { $0 > now }
            .min()
        undoWindowTask?.cancel()
        if let nextWindowEnd {
            undoWindowTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(nextWindowEnd.timeIntervalSinceNow + 0.2))
                guard !Task.isCancelled else { return }
                // A record queued before its hold was skipped while held: send it now, even
                // though it is already queued, unless this already started a send (Codex review).
                if self?.scheduleUploads() == false { await self?.sendNow() }
            }
        }
        return !new.isEmpty
    }

    func sendNow() async {
        guard let engine = writeTarget?.engine else { return }
        SyncLog.add("send: \(engine.state.pendingRecordZoneChanges.count) records waiting")
        sendsRunning += 1
        defer { sendsRunning -= 1 }
        do {
            try await Self.outsideCallbacks { try await engine.sendChanges() }
            SyncLog.add("send: done")
            clearSendProblem()
        } catch {
            SyncLog.add("send: threw \(String(reflecting: error))")
            SyncLog.note("send failed: \(SyncLog.words(error))")
            // Stopped, not refused (the app left the screen): the engine sends it again.
            guard !Self.wasStopped(error) else { return }
            report(error, doing: "send changes")
            sendProblem = problem
        }
    }

    /// Sends what is still waiting after a fetch that worked. `scheduleUploads` sends only what is
    /// new on the engine's list; an entry whose send failed (a bad signal) stays on that list and
    /// waited for the engine's own time, even when the app was opened again (11 Dec 2026).
    private func sendWhatStillWaits() {
        if scheduleUploads() { return }
        guard sendsRunning == 0, hasEntriesWaitingToSend else { return }
        Task { await sendNow() }
    }

    /// A send problem goes once a later send works.
    private func clearSendProblem() {
        if let sendProblem, problem == sendProblem { problem = nil }
        sendProblem = nil
    }

    /// CKSyncEngine stops the app ("BUG IN CLIENT OF CLOUDKIT") when it is awaited from inside one
    /// of its own delegate callbacks, and an ordinary `Task` started there carries that callback's
    /// context with it, through every `Task` it starts in turn. A detached task starts clean, as
    /// Apple's message advises. Every call that can lead back into the delegate goes through here.
    /// (Found on two real phones on 14 Nov 2026: a change arriving from the other phone queued a
    /// send, and the send ran inside the arrival's context.)
    private static func outsideCallbacks(_ work: @escaping @Sendable () async throws -> Void) async throws {
        try await Task.detached(operation: work).value
    }

    /// The app is going to the background: send everything now, inside a background task.
    func appDidEnterBackground() {
        stopChecking()
        guard isStarted else { return }
        SyncLog.note("app left the screen")
        store.applySync { $0.endUndoWindows() }
        let task = BackgroundTask(name: "Send feeds")
        scheduleUploads()
        Task {
            await sendNow()
            task.end()
        }
    }

    /// False while a held first's change is on its way to iCloud: Undo can no longer take it
    /// back (Codex review of T5 and T6). The Undo bar asks this with `undoHeld`'s own deadline.
    func mayUndo(_ id: String) -> Bool { inFlight[id] == nil }

    /// What to do with an entry on a sync engine's list of records to send.
    enum SendDecision: Equatable {
        /// Send the record now.
        case send
        /// Not yet (held for Undo): the entry stays on the list, and is queued again when the
        /// hold ends.
        case hold
        /// Nothing to send (already sent, or replaced by the other phone's copy, or gone): the
        /// entry comes off the list, as Apple asks. Left on, it stayed there for good, and every
        /// send asked about it again (found on the owner's phone, 18 Nov 2026).
        case drop
    }

    nonisolated static func sendDecision(needsUpload: Bool, uploadNotBefore: Date?, now: Date) -> SendDecision {
        guard needsUpload else { return .drop }
        if let until = uploadNotBefore, until > now { return .hold }
        return .send
    }

    /// The record to send for an entry on the engine's list, and whether the entry stays on it.
    func recordToSend(_ recordID: CKRecord.ID) -> (record: CKRecord?, keepOnList: Bool) {
        let answer = recordOrDecision(recordID)
        if !answer.keepOnList { SyncLog.add("send: nothing to send for \(recordID.recordName); taken off the list") }
        return answer
    }

    private func recordOrDecision(_ recordID: CKRecord.ID) -> (record: CKRecord?, keepOnList: Bool) {
        let name = recordID.recordName
        if let stored = store.data.events[name] {
            // The same rule as `eventsToUpload` (`HouseholdData.mayUpload`): a change queued earlier
            // never carries a held delete out before its Undo window ends (outside voice OE4).
            switch Self.sendDecision(needsUpload: stored.needsUpload, uploadNotBefore: stored.uploadNotBefore, now: Date()) {
            case .drop: return (nil, false)
            case .hold: return (nil, true)
            case .send: break
            }
            // From here until iCloud answers, its Undo is closed (`mayUndo`), whatever the clock
            // does next; iCloud's answer ends it for good (`didUploadEvent`).
            inFlight[name] = stored.localRevision
            return (RecordMapping.record(for: stored, zoneID: recordID.zoneID), true)
        }
        if let key = plainKey(cloudName: name, in: store.data), let stored = store.data.plainRecords[key] {
            guard Self.sendDecision(needsUpload: stored.needsUpload, uploadNotBefore: nil, now: Date()) == .send else {
                return (nil, false)
            }
            inFlight[name] = stored.localRevision
            return (RecordMapping.record(for: stored, zoneID: recordID.zoneID), true)
        }
        return (nil, false)
    }

    // MARK: Receiving

    /// Why this phone looks for the other phone's changes; for the log, and for how much is said.
    enum FetchReason: String {
        /// The app came to the screen.
        case opened
        /// Apple said something changed.
        case push
        /// The check every minute while the app is open.
        case minute
        /// A screen or an action that needs the newest entries.
        case asked
    }

    /// How often an open app looks for changes by itself. A push usually comes first, but Apple
    /// may hold pushes back (Low Power Mode, a busy phone), and then an app left open showed old
    /// feeds until it was closed and opened (11 Dec 2026, `25-sync-fixes.md`).
    nonisolated static let checkEvery: Duration = .seconds(60)

    /// True when the check every minute is due.
    nonisolated static func checkIsDue(lastTry: ContinuousClock.Instant?, fetchRunning: Bool,
                                       notBefore: ContinuousClock.Instant?, now: ContinuousClock.Instant) -> Bool {
        if fetchRunning { return false }
        if let notBefore, notBefore > now { return false }
        guard let lastTry else { return true }
        return lastTry.duration(to: now) >= checkEvery
    }

    /// The databases to fetch, the household's own first (`25-sync-fixes.md`): on the phone that
    /// joined, this parent's private database holds no feeds, and it came first until 11 Dec 2026.
    /// The check every minute needs only the household's.
    nonisolated static func fetchOrder(household: CKDatabase.Scope?, onlyHousehold: Bool = false) -> [CKDatabase.Scope] {
        if onlyHousehold, let household { return [household] }
        return household == .shared ? [.shared, .private] : [.private, .shared]
    }

    /// Starts the check every minute. The app calls it when it comes to the screen.
    func startChecking() {
        guard AppConfig.syncEnabled, minuteChecks == nil else { return }
        minuteChecks = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled, let self else { return }
                await checkIfDue()
            }
        }
    }

    private func stopChecking() {
        minuteChecks?.cancel()
        minuteChecks = nil
    }

    private func checkIfDue() async {
        guard role != .notSetUp, UIApplication.shared.applicationState == .active,
              Self.checkIsDue(lastTry: lastFetchTry, fetchRunning: fetchesRunning > 0,
                              notBefore: checkNotBefore, now: .now) else { return }
        await fetchNow(.minute)
    }

    /// A push came in, the app came to the foreground, or a minute went by with it open: fetch
    /// now. True when this fetch read the household (before there is one, both databases).
    @discardableResult
    func fetchNow(_ reason: FetchReason = .asked) async -> Bool {
        guard isStarted else { return false }
        lastFetchTry = .now
        fetchesRunning += 1
        // Down as soon as the household's own database has answered: the other one may take long,
        // and must not hold up the next check (Codex review of the sync fixes, 4).
        var counted = true
        func noLongerCounted() {
            if counted { fetchesRunning -= 1 }
            counted = false
        }
        defer { noLongerCounted() }
        if reason == .opened {
            SyncLog.note("app opened\(ProcessInfo.processInfo.isLowPowerModeEnabled ? ", Low Power Mode on" : "")")
        } else if reason == .push {
            SyncLog.note("told of a change")
        }
        // Asked again each time until it says yes: iCloud can be "temporarily unavailable" for a
        // moment, and one such answer stopped every fetch until the app was closed (11 Dec 2026).
        // The parent's own ID may be what failed: without it no photo moves (Codex's second review, 2).
        let accountWasAvailable = accountAvailable == true && memberID != nil
        if !accountWasAvailable { await refreshAccount() }
        guard accountAvailable == true else {
            problem = Self.notSignedIn
            return false
        }
        // An entry iCloud refused is tried again when a parent opens the app, not every minute.
        if reason != .minute { blocked.removeAll() }
        // Photos wait from the first engine's fetch to the last one's end, not just during each.
        // The first check after the account is back is for them too: their run had stopped.
        let quiet = reason == .minute && accountWasAvailable
        if quiet { quietCheck = true } else { onEngineFetch?(true) }
        defer { if quiet { quietCheck = false } else { onEngineFetch?(false) } }
        // One database's failure never keeps the other one waiting, unless the phone is offline.
        var failure: (any Error)?
        var allWorked = true
        var household = false
        let wasSetUp = householdScope != nil
        for scope in Self.fetchOrder(household: householdScope, onlyHousehold: reason == .minute) {
            guard let engine = scope == .private ? privateEngine : sharedEngine else { continue }
            do {
                // The private engine (the owner's feeds) never waits for this; the shared one
                // lists its zones first only while no owner is known (after a reinstall).
                if scope == .shared { await learnSharedPhotosZones() }
                let options = fetchOptions(for: scope)
                try await Self.outsideCallbacks { try await engine.fetchChanges(options) }
                if scope == householdScope {
                    household = true
                    noLongerCounted()
                    householdArrived(reason)
                }
            } catch {
                SyncLog.add("fetch (\(Self.key(scope))): threw \(String(reflecting: error))")
                SyncLog.note("fetch failed (\(Self.key(scope)), \(reason.rawValue)): \(SyncLog.words(error))")
                allWorked = false
                if householdScope == nil || scope == householdScope { failure = failure ?? error }
                if scope == householdScope { noLongerCounted() }
                // Only the household's own database is checked every minute, so only its wait counts
                // (Codex's second review, 3).
                if scope == householdScope, let wait = (error as? CKError)?.retryAfterSeconds {
                    checkNotBefore = .now + .seconds(wait)
                }
                if Self.isOffline(error) || Self.wasStopped(error) { break }
            }
        }
        // Before there is a household, both databases. Never when this fetch found that the
        // household has gone (Codex's second review, 5).
        if !household, !wasSetUp, householdScope == nil, allWorked {
            household = true
            householdArrived(reason)
        }
        guard household else {
            // Stopped means the app left the screen. A minute's check that fails for a passing
            // reason says nothing: the next one is a minute away.
            if let failure, !Self.wasStopped(failure), reason != .minute || Self.parentCanHelp(failure) {
                report(failure, doing: "fetch the other phone's changes")
                fetchProblem = problem
            }
            scheduleUploads()
            return false
        }
        if !householdFetchFailed, store.data.waitingForICloudSince != nil, !store.data.events.isEmpty,
           store.data.hasFeedsBack(plannedFrom: defaults.plannedFeedStarts, now: Date()) {
            // The household has been read, and the feeds the alerts were planned from are back:
            // the alerts are planned normally again (CEO review D18). An empty fetch (a share
            // that has gone), or one without those feeds, leaves the phone waiting, for a day
            // at most.
            store.applySync { $0.waitingForICloudSince = nil }
            SyncLog.note("file: filled again from iCloud")
        }
        return true
    }

    /// The household's own database has been read: the screens say when, a message that it
    /// couldn't be goes, and what still waits here is sent, without waiting for the other database.
    private func householdArrived(_ reason: FetchReason) {
        lastFetchAt = Date()
        if reason != .minute { lastNewsAt = Date() }
        if problem == Self.notSignedIn || problem == Self.offline || problem == fetchProblem { problem = nil }
        fetchProblem = nil
        sendWhatStillWaits()
    }

    /// The app or iOS ended the request; nothing is wrong, and it is done again later.
    nonisolated static func wasStopped(_ error: any Error) -> Bool {
        error is CancellationError || (error as? CKError)?.code == .operationCancelled
    }

    nonisolated static func isOffline(_ error: any Error) -> Bool {
        guard let code = (error as? CKError)?.code else { return false }
        return code == .networkUnavailable || code == .networkFailure
    }

    /// An error a parent can do something about: no internet, or no iCloud account.
    nonisolated static func parentCanHelp(_ error: any Error) -> Bool {
        guard let code = (error as? CKError)?.code else { return false }
        return isOffline(error) || code == .notAuthenticated || code == .accountTemporarilyUnavailable
    }

    /// Sets the plain message for the parents, and keeps the full error for the Tests screen.
    private func report(_ error: any Error, doing action: String) {
        problem = Self.describe(error, doing: action)
        errorDetail = Self.detail(error, doing: action)
    }

    private static func detail(_ error: any Error, doing action: String) -> String {
        "\(Date().formatted(date: .omitted, time: .standard)), \(action): \(String(reflecting: error))"
    }

    static let notSignedIn = "This phone isn't signed in to iCloud, so feeds don't reach the other phone. They are saved here."
    static let storageFull = "The iCloud storage of the parent who shares the household is full. Feeds stay on this phone until there is space."
    static let offline = "No internet connection. Feeds are saved on this phone and go to the other phone when it's back."

    /// Plain words for an error, for the banner.
    static func describe(_ error: any Error, doing action: String) -> String {
        if let error = error as? CKError {
            switch error.code {
            case .notAuthenticated, .accountTemporarilyUnavailable: return notSignedIn
            case .networkUnavailable, .networkFailure: return offline
            default: break
            }
        }
        return "Couldn't \(action): \(error.localizedDescription)"
    }

    func handlePush() async -> UIBackgroundFetchResult {
        start()
        let before = store.data
        await fetchNow(.push)
        return store.data == before ? .noData : .newData
    }

    func handle(_ event: CKSyncEngine.Event, scope: CKDatabase.Scope) async {
        switch event {
        case .willFetchChanges:
            if quietCheck {
                quietFetches.insert(scope)
            } else {
                quietFetches.remove(scope)
                onEngineFetch?(true)
            }
            if scope == householdScope { householdZoneFailedThisFetch = false }

        case .didFetchRecordZoneChanges(let fetched):
            if scope == householdScope, fetched.zoneID == writeTarget?.zoneID, let error = fetched.error {
                householdZoneFailedThisFetch = true
                SyncLog.add("fetch of the household zone failed: \(String(reflecting: error))")
                SyncLog.note("fetch of the household failed: \(SyncLog.words(error))")
            }

        case .didFetchChanges:
            if quietFetches.remove(scope) == nil {
                onEngineFetch?(false)
            } else if quietNews {
                // A minute's check that brought something, such as a first: its photos may start.
                quietNews = false
                onSent?()
            }
            // Only a fetch of the household that worked counts as "Checked with iCloud", and only
            // then are entries an older build left without a value read again, after the
            // household's own changes have arrived.
            if scope == householdScope {
                householdFetchFailed = householdZoneFailedThisFetch
                if !householdZoneFailedThisFetch {
                    lastCompletedFetchAt = Date()
                    await fetchMissingWhoValues()
                }
            }

        case .stateUpdate(let update):
            let state = try? JSONEncoder().encode(update.stateSerialization)
            store.keepSyncState(state, for: Self.key(scope))

        case .accountChange(let change):
            SyncLog.note("iCloud account changed")
            switch change.changeType {
            case .signIn:
                problem = nil
            case .signOut:
                problem = "This phone signed out of iCloud. Feeds stay on this phone, but they don't reach the other phone."
            case .switchAccounts:
                problem = "This phone switched iCloud accounts. Feeds stay on this phone; check the household in Settings."
            @unknown default:
                break
            }
            await refreshAccount()

        case .fetchedDatabaseChanges(let changes):
            let photosOwners = changes.modifications.map(\.zoneID).filter { $0.zoneName == AppConfig.photosZoneName }.map(\.ownerName)
            if !photosOwners.isEmpty, !photosZoneOwners.isSuperset(of: photosOwners) {
                photosZoneOwners.formUnion(photosOwners)
                defaults.set(photosZoneOwners.sorted(), forKey: "photosZoneOwners")
            }
            for modification in changes.modifications where modification.zoneID.zoneName == Self.zoneName {
                setRole(scope == .private ? .owner : .member(ownerName: modification.zoneID.ownerName))
            }
            for deletion in changes.deletions where deletion.zoneID.zoneName == Self.zoneName {
                let mine = (scope == .private && role == .owner) || (scope == .shared && role != .owner)
                guard mine else { continue }
                // Round 2, S9: keep everything on this phone and say so. Never delete anything here.
                problem = "The shared household is gone from iCloud. Feeds and alerts on this phone are kept."
                setRole(.notSetUp)
            }

        case .fetchedRecordZoneChanges(let changes):
            SyncLog.add("fetched (\(Self.key(scope))): \(changes.modifications.map { "\($0.record.recordType) \($0.record.recordID.recordName)" }), deleted \(changes.deletions.count)")
            SyncLog.note("got \(changes.modifications.count) (\(Self.key(scope)))")
            if quietFetches.contains(scope) { quietNews = true }
            var older = 0
            store.applySync { data in
                for modification in changes.modifications {
                    // Read before this phone's own latest save of the same entry: it would undo it.
                    if leftOutAsOlder(modification.record, in: &data) {
                        older += 1
                    } else {
                        Self.receive(modification.record, into: &data)
                    }
                }
                for deletion in changes.deletions {
                    if deletion.recordType == "Event" {
                        data.removeEvent(deletion.recordID.recordName)
                    } else if let type = PlainRecordType(rawValue: deletion.recordType) {
                        let name = RecordMapping.localName(cloudName: deletion.recordID.recordName, type: type)
                        data.removePlainRecord("\(type.rawValue)/\(name)")
                    } else {
                        // A kind of record a newer build wrote: its kept copy goes too (step 0).
                        data.removePlainRecord("\(deletion.recordType)/\(deletion.recordID.recordName)")
                    }
                }
            }
            if older > 0 { SyncLog.note("left out \(older) older than this phone's own") }
            lastFetchAt = Date()
            lastNewsAt = Date()
            scheduleUploads()

        case .sentDatabaseChanges(let sent):
            SyncLog.add("sent zones: saved \(sent.savedZones.map(\.zoneID.zoneName)), failed \(sent.failedZoneSaves.map { "\($0.zone.zoneID.zoneName): \(String(reflecting: $0.error))" })")
            for zone in sent.savedZones where zone.zoneID.zoneName == Self.zoneName {
                setRole(.owner)
            }
            for failure in sent.failedZoneSaves {
                problem = "Couldn't make the household in iCloud: \(failure.error.localizedDescription)"
            }

        case .sentRecordZoneChanges(let sent):
            SyncLog.note("sent \(sent.savedRecords.count)\(sent.failedRecordSaves.isEmpty ? "" : ", not saved \(sent.failedRecordSaves.map { SyncLog.words($0.error) })")")
            SyncLog.add("sent records: saved \(sent.savedRecords.map { "\($0.recordType) \($0.recordID.recordName)" })")
            store.applySync { data in
                for record in sent.savedRecords {
                    let name = record.recordID.recordName
                    olderClashes.remove(name)
                    let fields = RecordMapping.systemFields(of: record)
                    let revision = inFlight.removeValue(forKey: name) ?? -1
                    if data.events[name] != nil {
                        data.didUploadEvent(name, sentRevision: revision, systemFields: fields, serverCreatedAt: record.creationDate,
                                            savedStart: RecordMapping.savedStart(of: record))
                    } else if let key = plainKey(cloudName: name, in: data) {
                        data.didUploadPlainRecord(key, sentRevision: revision, systemFields: fields)
                    }
                }
            }
            for failure in sent.failedRecordSaves {
                SyncLog.add("sent records: FAILED \(failure.record.recordType) \(failure.record.recordID.recordName), code \(failure.error.code.rawValue): \(String(reflecting: failure.error))")
                handleFailedSave(failure.record, error: failure.error)
            }
            if sent.failedRecordSaves.isEmpty, !sent.savedRecords.isEmpty {
                clearSendProblem()
                if problem == Self.storageFull { problem = nil } // there is space again
            }
            lastSendAt = Date()
            scheduleUploads()
            onSent?()

        default:
            break
        }
    }

    /// Set once this launch has looked for "who does what" values to fetch again.
    private var checkedMissingWhoValues = false

    /// Once per launch, after a fetch: the entries whose "done by" or "got up" an older build
    /// dropped from this phone's file are fetched again by name from the household zone, and
    /// received as any fetched record is, so a waiting local change still merges (engineering
    /// review of "who does what", E3, D9 A). The sync engines are never reset. An entry iCloud has
    /// no value for either is noted as checked and never fetched again.
    private func fetchMissingWhoValues() async {
        guard !checkedMissingWhoValues, let target = writeTarget else { return }
        checkedMissingWhoValues = true
        let ids = store.data.entriesMissingWhoValues
        guard !ids.isEmpty else { return }
        // Each entry as it is now. One that changes while the read is out (the sync engine brought
        // a newer copy, or this phone changed it) keeps its newer copy: the read's may be older,
        // and an older feed could bring a deleted feed back and move the alarms (Codex review of
        // the build, 21 Nov 2026). It is read again at the next launch.
        let before = Dictionary(uniqueKeysWithValues: ids.compactMap { id in
            store.data.events[id].map { (id, WhoReadBasis(revision: $0.localRevision, systemFields: $0.systemFields)) }
        })
        let database = switch role {
        case .owner: container.privateCloudDatabase
        default: container.sharedCloudDatabase
        }
        do {
            let results = try await database.records(for: ids.map { CKRecord.ID(recordName: $0, zoneID: target.zoneID) })
            var answered: [String] = []
            store.applySync { data in
                for (recordID, result) in results {
                    let name = recordID.recordName
                    let now = data.events[name].map { WhoReadBasis(revision: $0.localRevision, systemFields: $0.systemFields) }
                    guard now == before[name] else { continue }
                    switch result {
                    case .success(let record):
                        Self.receive(record, into: &data)
                        answered.append(name)
                    case .failure(let error as CKError) where error.code == .unknownItem:
                        answered.append(name)
                    case .failure:
                        break // tried again at the next launch
                    }
                }
                data.noteWhoValuesFetched(answered)
            }
            SyncLog.add("who: fetched \(answered.count) of \(ids.count) entries missing a value; checked and still missing \(store.data.whoValuesChecked.count)")
            scheduleUploads()
        } catch {
            SyncLog.add("who: fetching entries missing a value failed: \(String(reflecting: error))")
        }
    }

    /// What an entry was when a read by name went out, to tell whether it changed meanwhile.
    private struct WhoReadBasis: Equatable {
        var revision: Int
        var systemFields: Data?
    }

    private static func receive(_ record: CKRecord, into data: inout HouseholdData) {
        let fields = RecordMapping.systemFields(of: record)
        if let event = RecordMapping.event(from: record) {
            data.receiveEvent(event, systemFields: fields)
        } else if let plain = RecordMapping.plainRecord(from: record) {
            data.receivePlainRecord(plain, systemFields: fields)
        }
    }

    /// The failures the sync engine sends again by itself, as Apple's sample lists them, with the
    /// two that ask to wait. A stopped save (`operationCancelled`: the app left the screen while it
    /// was on its way) was counted as refused until 11 Dec 2026: it said "Couldn't save a change"
    /// and held the entry back until the app was opened again.
    nonisolated static func engineTriesAgain(_ code: CKError.Code) -> Bool {
        switch code {
        case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable, .requestRateLimited,
             .notAuthenticated, .accountTemporarilyUnavailable, .operationCancelled:
            true
        default:
            false
        }
    }

    private func handleFailedSave(_ record: CKRecord, error: CKError) {
        let name = record.recordID.recordName
        inFlight[name] = nil
        switch error.code {
        case .serverRecordChanged:
            // A save clash: merge this phone's changes onto iCloud's copy; they go again if needed.
            if let server = error.serverRecord {
                store.applySync { data in
                    // A fetch may have brought a newer copy before this answer came: the older one
                    // must not undo it (a feed's start moved earlier, say, which the alarms read). A
                    // change still waiting goes again on top of the newer copy. Twice running, the
                    // answer is taken, so a save can never go round for ever.
                    if !olderClashes.contains(name), leftOutAsOlder(server, in: &data) {
                        olderClashes.insert(name)
                    } else {
                        olderClashes.remove(name)
                        Self.receive(server, into: &data)
                    }
                }
            }
        case .zoneNotFound:
            if role == .owner, let privateEngine {
                privateEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: ownZoneID))])
            } else {
                problem = "The shared household is gone from iCloud. Feeds on this phone are kept."
                blocked.insert(name)
            }
        case .unknownItem:
            // iCloud no longer has the version ours was based on: send it as a fresh record.
            store.applySync { data in
                data.events[name]?.systemFields = nil
                if let key = plainKey(cloudName: name, in: data) {
                    data.plainRecords[key]?.systemFields = nil
                }
            }
        case .quotaExceeded:
            // Round 2, S8.
            problem = Self.storageFull
            blocked.insert(name)
        case let code where Self.engineTriesAgain(code):
            break
        default:
            problem = "Couldn't save a change: \(error.localizedDescription)"
            sendProblem = problem
            errorDetail = Self.detail(error, doing: "save \(record.recordType)")
            blocked.insert(name)
        }
    }

    // MARK: What a fetch leaves out

    /// The options for the fetches this class starts: a push or coming to the foreground
    /// (`fetchNow`) and joining (`accept`). The engines' own fetches go through
    /// `fetchScope(restricting:for:)`. So no fetch, including one added later, includes the photos
    /// zone (eng D8, OE1a, 18 Nov 2026).
    func fetchOptions(for scope: CKDatabase.Scope) -> CKSyncEngine.FetchChangesOptions {
        CKSyncEngine.FetchChangesOptions(scope: fetchScope(restricting: .all, for: scope))
    }

    /// After a reinstall, before the role is known, the shared database's photos zones aren't
    /// known either, so a first fetch could include one. The zone list (no records) names them;
    /// asked once a launch, only while no owner is known (Codex review of T5 and T6).
    func learnSharedPhotosZones() async {
        guard !sharedZonesListed, joiningOwner == nil, photosZoneOwners.isEmpty else { return }
        if case .member = role { return }
        // One listing at a time: a second fetch waits for the one already asking.
        if let sharedZonesTask {
            await sharedZonesTask.value
            return
        }
        let database = container.sharedCloudDatabase
        let task = Task { [weak self] in
            let zones = try? await database.allRecordZones()
            guard let self else { return }
            sharedZonesTask = nil
            guard let zones else { return }
            sharedZonesListed = true
            let owners = zones.map(\.zoneID).filter { $0.zoneName == AppConfig.photosZoneName }.map(\.ownerName)
            guard !owners.isEmpty else { return }
            photosZoneOwners.formUnion(owners)
            defaults.set(photosZoneOwners.sorted(), forKey: "photosZoneOwners")
        }
        sharedZonesTask = task
        await task.value
    }

    /// `given` with the photos zones left out, for the engine of `scope`.
    func fetchScope(restricting given: CKSyncEngine.FetchChangesOptions.Scope,
                    for scope: CKDatabase.Scope) -> CKSyncEngine.FetchChangesOptions.Scope {
        Self.restricted(given, leavingOut: Self.photosZoneIDs(for: scope, role: role, joiningOwner: joiningOwner,
                                                              knownOwners: photosZoneOwners))
    }

    /// The photos zones a fetch by the engine of `scope` leaves out, by full ID: the owner's own
    /// (private database), and the one under the household owner's name (shared database), as
    /// `writeTarget` names the household zone. The owner's name comes from the role, from the
    /// invite while joining, and from every photos zone this phone has been told about, so the
    /// zone stays out even if the role is lost. It changes nothing until the journal makes a
    /// photos zone.
    static func photosZoneIDs(for scope: CKDatabase.Scope, role: Role, joiningOwner: String? = nil,
                              knownOwners: Set<String> = []) -> [CKRecordZone.ID] {
        var owners = knownOwners
        switch scope {
        case .private:
            owners.insert(CKCurrentUserDefaultName)
        case .shared:
            if case .member(let name) = role { owners.insert(name) }
            if let joiningOwner { owners.insert(joiningOwner) }
        default:
            break
        }
        return owners.sorted().map { CKRecordZone.ID(zoneName: AppConfig.photosZoneName, ownerName: $0) }
    }

    /// `scope` with `photos` left out. An explicit fetch's own exclusions are kept.
    static func restricted(_ scope: CKSyncEngine.FetchChangesOptions.Scope,
                           leavingOut photos: [CKRecordZone.ID]) -> CKSyncEngine.FetchChangesOptions.Scope {
        switch scope {
        case .all:
            return .allExcluding(photos)
        case .allExcluding(let excluded):
            return .allExcluding(excluded + photos.filter { !excluded.contains($0) })
        case .zoneIDs(let zones):
            return .zoneIDs(zones.filter { !photos.contains($0) })
        @unknown default:
            return .allExcluding(photos)
        }
    }

    // MARK: Helpers

    private static func key(_ scope: CKDatabase.Scope) -> String { scope == .private ? "private" : "shared" }

    /// True, and `record` must not be taken, when it is older than this phone's own copy. What it
    /// says of when a feed's start was first saved is kept, as the alarms read that.
    private func leftOutAsOlder(_ record: CKRecord, in data: inout HouseholdData) -> Bool {
        guard RecordMapping.isOlder(record, than: keptFields(of: record, in: data)) else { return false }
        if let event = RecordMapping.event(from: record) { data.noteOlderCopy(of: event) }
        return true
    }

    /// The system fields kept with this phone's copy of `record`, if it has one.
    private func keptFields(of record: CKRecord, in data: HouseholdData) -> Data? {
        let name = record.recordID.recordName
        if record.recordType == "Event" { return data.events[name]?.systemFields }
        return plainKey(cloudName: name, in: data).flatMap { data.plainRecords[$0]?.systemFields }
    }

    /// The phone's key for the plain record iCloud knows by `cloudName`.
    private func plainKey(cloudName: String, in data: HouseholdData) -> String? {
        data.plainRecords.first { RecordMapping.cloudName(of: $0.value.record) == cloudName }?.key
    }

    private func savedState(for scope: CKDatabase.Scope) -> CKSyncEngine.State.Serialization? {
        guard let data = store.data.syncState[Self.key(scope)] else { return nil }
        return try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
    }

    func clearProblem() { problem = nil }
}

/// Hands sync engine calls to `HouseholdSync` on the main actor. One per database.
final class SyncEngineDelegate: CKSyncEngineDelegate {
    let scope: CKDatabase.Scope

    init(scope: CKDatabase.Scope) {
        self.scope = scope
    }

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        await AppModel.shared.sync.handle(event, scope: scope)
    }

    /// Every fetch, the automatic ones too, leaves out the photos zone (eng D8).
    func nextFetchChangesOptions(_ context: CKSyncEngine.FetchChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.FetchChangesOptions {
        if scope == .shared { await AppModel.shared.sync.learnSharedPhotosZones() }
        var options = context.options
        options.scope = await AppModel.shared.sync.fetchScope(restricting: context.options.scope, for: scope)
        return options
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        guard !changes.isEmpty else { return nil }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { recordID in
            let answer = await AppModel.shared.sync.recordToSend(recordID)
            if !answer.keepOnList {
                syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(recordID)])
            }
            return answer.record
        }
    }
}

/// Apple's invite sheet reports here.
@MainActor
final class InviteSheetDelegate: NSObject, UICloudSharingControllerDelegate {
    private let report: @MainActor (String) -> Void
    /// The sheet changed who is in the household: the photos share follows at once (outside voice
    /// OE7), as the sheet can remove a parent without telling the app otherwise.
    private let sharesChanged: @MainActor () -> Void

    init(report: @escaping @MainActor (String) -> Void, sharesChanged: @escaping @MainActor () -> Void) {
        self.report = report
        self.sharesChanged = sharesChanged
    }

    func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: any Error) {
        report("The invite couldn't be saved: \(error.localizedDescription)")
    }

    func cloudSharingControllerDidSaveShare(_ csc: UICloudSharingController) { sharesChanged() }

    func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) { sharesChanged() }

    func itemTitle(for csc: UICloudSharingController) -> String? { "Little Log household" }
}

/// Asks iOS for a little time to finish sending after the app leaves the screen.
@MainActor
final class BackgroundTask {
    private var id: UIBackgroundTaskIdentifier = .invalid

    init(name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
