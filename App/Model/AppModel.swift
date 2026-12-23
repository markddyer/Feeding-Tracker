import FeedingCore
import Foundation

/// Values from the generated Info.plist, which differ between Feeding and Feeding Dev.
enum AppConfig {
    static var containerID: String {
        Bundle.main.object(forInfoDictionaryKey: "FeedingCloudKitContainer") as? String ?? ""
    }

    static var appGroupID: String {
        Bundle.main.object(forInfoDictionaryKey: "FeedingAppGroup") as? String ?? ""
    }

    /// The iCloud zone the milestones journal keeps its photos and videos in, apart from the
    /// household zone. No sync engine fetch ever includes it (`HouseholdSync.fetchScope`), so a
    /// push-woken fetch, which the alarms wait on, never downloads a photo (eng D8, 18 Nov 2026).
    static let photosZoneName = "Photos"

    /// Both apps sync. Feeding (the real app) does since the parents' go-ahead to deploy the schema
    /// to CloudKit Production, journal included (19 Nov 2026, `08-going-live.md`, G1).
    static var syncEnabled: Bool { true }

    /// The journal's photos in iCloud (`MediaSync`), with the household's sync.
    static var photosEnabled: Bool { syncEnabled }

    /// Feeding Dev only: "Alarms and notices off" (`08-going-live.md`, G4), so Feeding Dev, kept
    /// for testing, never rings beside the real app. On this phone only. Always false in Feeding.
    static let alertsOffKey = "dev.alertsOff"

    static var alertsOff: Bool {
        #if FEEDING_DEV
        UserDefaults(suiteName: appGroupID)?.bool(forKey: alertsOffKey) ?? false
        #else
        false
        #endif
    }
}

/// The app's long-lived parts.
@MainActor
final class AppModel {
    static let shared = AppModel()

    let store: HouseholdStore
    let sync: HouseholdSync
    let media: MediaSync
    let reconciler: Reconciler
    let nightAskNotifier: NightAskNotifier
    let timeOffNotifier: TimeOffNotifier
    let newFirstNotifier: NewFirstNotifier
    /// Videos made smaller after Save (step 2, D16).
    private(set) var videos: VideoQueue!
    let widgets = WidgetRefresher()
    let watch = WatchRelay()
    /// The notice of new firsts under way, and the data for one more run after it.
    private var newFirstsTask: Task<Void, Never>?
    private var newFirstsAgain: HouseholdData?

    private init() {
        store = HouseholdStore()
        sync = HouseholdSync(store: store)
        let defaults = UserDefaults(suiteName: AppConfig.appGroupID) ?? .standard
        let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConfig.appGroupID)
        media = MediaSync(store: store, household: sync, files: MediaFiles.appGroup(), defaults: defaults,
                          queueFile: group?.appendingPathComponent("media-uploads.json"))
        reconciler = Reconciler(store: store, sync: sync, defaults: defaults)
        // Photos move only when the household's own sync lets them: a fetch running stops a
        // download, and a send or fetch ending lets them go on (eng D3, D9).
        sync.onEngineFetch = { [weak media] started in media?.engineFetch(started: started) }
        sync.onSent = { [weak media] in media?.kick() }
        nightAskNotifier = NightAskNotifier(defaults: defaults)
        timeOffNotifier = TimeOffNotifier(defaults: defaults)
        newFirstNotifier = NewFirstNotifier(defaults: defaults)
        // After any change, from this phone or the other: if both parents tapped Start feed at
        // once, this phone's copy (hidden on the screens) finishes when the first feed does. An
        // ask, or its answer, from the other phone becomes a notification.
        let reconcile = store.onDataChange
        store.onDataChange = { [weak self] in
            self?.finishStrandedDuplicates()
            self?.endInterruptedSleeps()
            reconcile?()
            Task { await self?.tellAskNews() }
            if let self { watch.update(self) }
        }
        // The widgets and Siri's medicine list read the file, so they hear of a change once the
        // file holds it (`24-faster-screens.md`: the file is written on its own thread now).
        store.onSaved = { [weak self] written in self?.widgets.update(written) }
        widgets.update(store.data)
        reconciler.onRunFinished = { [weak self] planned in self?.tellNewFirsts(planned: planned) }
        videos = VideoQueue.live(store: store, media: media) { [weak self] in self?.me }
    }

    /// True for an item this phone knows to be a video.
    func isVideo(_ id: String) -> Bool {
        // Asked again on the screens when the item's file arrives.
        _ = media.fileVersions[id]
        return videos.holds(id) || media.kind(of: id) == .video
    }

    /// The notice of a first logged on the other phone (X1), from the data an alert run planned
    /// the alerts from, once that run is over. One at a time; a request meanwhile runs after it.
    private func tellNewFirsts(planned: HouseholdData) {
        guard newFirstsTask == nil else {
            newFirstsAgain = planned
            return
        }
        newFirstsTask = Task { [weak self] in
            var next: HouseholdData? = planned
            while let data = next, let self {
                await newFirstNotifier.update(planned: data, current: { self.store.data }, me: me, names: memberNames,
                                              fetchedOnce: sync.lastFetchAt != nil)
                next = newFirstsAgain
                newFirstsAgain = nil
            }
            self?.newFirstsTask = nil
        }
    }

    /// For a push: waits for the notices under way so they go before the app sleeps again, but
    /// never longer than `limit`.
    func waitForNewFirsts(upTo limit: Duration) async {
        guard let task = newFirstsTask else { return }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await task.value }
            group.addTask { try? await Task.sleep(for: limit) }
            await group.next()
            group.cancelAll()
        }
    }

    /// Notifications about asks to take a night, and about time off. Also awaited after a push, so
    /// it runs before the app goes back to sleep.
    func tellAskNews() async {
        await nightAskNotifier.update(data: store.data, me: me, names: memberNames)
        await timeOffNotifier.update(data: store.data, me: me, names: memberNames)
    }

    /// Ends this parent's hidden copies of a feed that has finished. Only this parent's own
    /// records, so the two phones never edit the same one.
    private func finishStrandedDuplicates() {
        guard let me, !store.data.strandedDuplicates(by: me).isEmpty else { return }
        store.change { $0.finishStrandedDuplicates(by: me, now: Date()) }
    }

    /// A sleep still running when a later feed began ends at that feed (the users' choice O), for
    /// sleeps and feeds that reached this phone in a different order (`endSleepsInterruptedByFeeds`).
    private func endInterruptedSleeps() {
        guard let me else { return }
        store.change { $0.endSleepsInterruptedByFeeds(by: me, now: Date()) }
    }

    /// This parent: their iCloud user record name. The simulator has no iCloud, so Feeding Dev
    /// uses a stand-in there, to look at the screens.
    var me: MemberID? {
        #if FEEDING_DEV && targetEnvironment(simulator)
        sync.memberID ?? "simulator-parent"
        #else
        sync.memberID
        #endif
    }

    /// The baby the screens show: the first one not archived.
    var baby: PlainRecord? {
        store.data.currentBaby
    }

    /// Display names by member ID, from the Member records.
    var memberNames: [MemberID: String] {
        var names: [MemberID: String] = [:]
        for record in store.data.plainRecords(of: .member) {
            if let payload = PayloadCoder.decode(MemberPayload.self, from: record.payload) {
                names[MemberID(rawValue: record.name)] = payload.displayName
            }
        }
        return names
    }

    /// Each parent's colour, from their Member record. A name this version can't read falls back
    /// to the defaults: sunflower for the first parent and teal for the second, in record-name
    /// order, so both phones agree.
    var memberColours: [MemberID: ParentColour] {
        var colours: [MemberID: ParentColour] = [:]
        let records = store.data.plainRecords(of: .member).sorted { $0.name < $1.name }
        for (index, record) in records.enumerated() {
            let saved = PayloadCoder.decode(MemberPayload.self, from: record.payload).flatMap { ParentColour(named: $0.colour) }
            colours[MemberID(rawValue: record.name)] = saved ?? (index == 0 ? .sunflower : .teal)
        }
        return colours
    }

    /// The baby's details (name, birth date), when this version can read them.
    var babyDetails: BabyPayload? {
        baby.flatMap { PayloadCoder.decode(BabyPayload.self, from: $0.payload) }
    }
}
