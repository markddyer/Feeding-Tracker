import FeedingCore
import Foundation
import Observation
import UIKit

/// The phone's own copy of the household, kept in one file in the App Group, so widgets and the
/// watch can read it later. Every change is written straight away. Most are written on the
/// writer's own thread (`HouseholdFileWriter`), so the screens never wait for them; a change the
/// alarms read, such as a feed deleted or moved earlier, or a setting, is in the file before the
/// change returns (`HouseholdData.mustBeSavedAtOnce`, `docs/planning/24-faster-screens.md`). The
/// rules live in `HouseholdData`.
@MainActor
@Observable
final class HouseholdStore {
    private(set) var data = HouseholdData()
    /// Shown to the parents when the file couldn't be used.
    private(set) var problem: String?

    /// Called after each change made on this phone, so sync can send it.
    @ObservationIgnored var onLocalChange: (@MainActor () -> Void)?
    /// Called after any change, from this phone or from sync, so the alerts are worked out again.
    @ObservationIgnored var onDataChange: (@MainActor () -> Void)?
    /// Called once the file holds a change, with what it holds: the widgets read the file, so
    /// they are told to read it again only then.
    @ObservationIgnored var onSaved: (@MainActor (HouseholdData) -> Void)?
    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private let writer: HouseholdFileWriter?
    /// False when a newer app version wrote the file: it must never be overwritten.
    @ObservationIgnored private var canSave = true
    /// What the screens show for each baby, worked out once for each change (`visible`).
    @ObservationIgnored private var shown: [String: [EventSnapshot]] = [:]
    /// The time off entries, worked out once for each change (`timeOffEntries`).
    @ObservationIgnored private var shownTimeOff: [TimeOffEntry]?
    /// The number of the last save asked for, and of the last one the widgets were told of
    /// (`publish`).
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var publishedRevision = 0
    /// The number of the save whose failure `problem` shows, if it shows one: a newer save that
    /// works takes the message away, as the file then holds everything (Codex's third review).
    @ObservationIgnored private var failedRevision: Int?

    static let fileOptions: Data.WritingOptions = .completeFileProtectionUntilFirstUserAuthentication

    convenience init() {
        let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConfig.appGroupID)
        self.init(fileURL: folder?.appendingPathComponent("household.json"))
    }

    /// The store kept in `fileURL`. Tests pass a stand-in file, and `alarmsSet` so the real
    /// App Group's alarm list is never read.
    init(fileURL: URL?, alarmsSet: (() -> Bool)? = nil) {
        self.fileURL = fileURL
        writer = fileURL.map { HouseholdFileWriter(url: $0, options: Self.fileOptions) }
        guard let fileURL else {
            problem = "The app's shared folder is missing, so nothing can be saved."
            canSave = false
            return
        }
        do {
            if let loaded = try HouseholdFile.load(from: fileURL) {
                data = loaded
                // Step 0 (CEO review D18): what a newer build wrote and this one can't read is kept.
                let kept = loaded.keptEvents.count + loaded.keptPlainRecords.count + loaded.keptParts.count
                if kept > 0 { SyncLog.add("file: kept \(kept) entries this build can't read") }
            } else if (alarmsSet ?? Self.alarmsWereSet)() {
                // No file, yet alarms were set from one: it went missing. Wait for iCloud as for
                // an unreadable file, so no alert already set is cancelled (Codex review of T3 and T4).
                SyncLog.add("file: missing, with alarms set; waiting for iCloud")
                data.waitingForICloudSince = Date()
                save()
            }
        } catch HouseholdFile.LoadError.newerFormat {
            problem = "A newer version of the app saved this phone's data. Update the app to use it."
            canSave = false
            data.waitingForICloudSince = Date()
        } catch {
            // Keep the unreadable file for a look later, start empty, and let iCloud fill it again.
            let aside = fileURL.deletingLastPathComponent()
                .appendingPathComponent("household-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: fileURL, to: aside)
            problem = "This phone's saved data couldn't be read. It will come back from iCloud."
            // Until it has (a day at most), no alert already set is cancelled (CEO review D18).
            data.waitingForICloudSince = Date()
            save()
        }
    }

    /// True when the alert scheduler remembers alarms it set (`AlertScheduler.scheduledAlarms`).
    private static func alarmsWereSet() -> Bool {
        guard let saved = UserDefaults(suiteName: AppConfig.appGroupID)?.data(forKey: "scheduledAlarms"),
              let alarms = try? JSONDecoder().decode([ScheduledAlarm].self, from: saved) else { return false }
        return !alarms.isEmpty
    }

    /// What the screens show for `babyID` (`HouseholdData.visibleSnapshots`): worked out the first
    /// time it is asked for after a change, and kept until the next one, so Home, the graphs and
    /// the watch don't each work it out again (`docs/planning/24-faster-screens.md`). It reads
    /// `data`, so a screen that shows it is redrawn after every change, as before.
    func visible(babyID: String) -> [EventSnapshot] {
        let data = data
        if let kept = shown[babyID] { return kept }
        let list = data.visibleSnapshots(babyID: babyID)
        shown[babyID] = list
        return list
    }

    /// The time off that stands (`docs/planning/26-time-off.md`), kept until the next change in the
    /// same way: the tab and its badge both read it.
    var timeOffEntries: [TimeOffEntry] {
        let data = data
        if let shownTimeOff { return shownTimeOff }
        let entries = data.timeOffEntries
        shownTimeOff = entries
        return entries
    }

    private func forgetShown() {
        shown = [:]
        shownTimeOff = nil
    }

    /// A change made on this phone. It is saved and handed to sync. A change that changes nothing
    /// is ignored, so nothing can loop.
    @discardableResult
    func change<T>(_ body: (inout HouseholdData) -> T) -> T {
        let before = data
        let result = body(&data)
        guard data != before else { return result }
        forgetShown()
        save(before: before)
        onLocalChange?()
        onDataChange?()
        return result
    }

    /// A change the parent is told is saved only once it is on this phone (the Journal's Save,
    /// eng OV3, task T17): the file is written first. If the write fails, the change is put back,
    /// nothing is sent, and `saved` is false, so the form stays open and says so. A change that
    /// changes nothing counts as saved. Feeds tapped in the app keep `change`, which never holds a
    /// feed back. The watch's taps use this, with their answer in the same save (`WatchRelay`): one
    /// not saved has no answer, and the watch keeps it and sends it again. So does "seen it" for
    /// the other phone's changes (`Reconciler`): it is sent only once this phone's file holds both
    /// the change and the answer, so a restart can never take this phone back to the old rota or
    /// settings after the other phone has stopped alerting for it (Codex's review, 2).
    func changeChecked<T>(_ body: (inout HouseholdData) -> T) -> (result: T, saved: Bool) {
        let before = data
        let result = body(&data)
        guard data != before else { return (result, true) }
        forgetShown()
        guard canSave, let writer else {
            data = before
            return (result, false)
        }
        revision += 1
        do {
            // Waits for the file, after any write still under way, so the answer is true.
            try writer.writeNow(data)
        } catch {
            data = before
            SyncLog.add("file: a checked change couldn't be saved on this phone; put back: \(type(of: error))")
            return (result, false)
        }
        publish(data, revision: revision)
        onLocalChange?()
        onDataChange?()
        return (result, true)
    }

    /// A change that came from sync. It is saved, but doesn't start another upload by itself.
    func applySync(_ body: (inout HouseholdData) -> Void) {
        let before = data
        body(&data)
        guard data != before else { return }
        forgetShown()
        save(before: before)
        onDataChange?()
    }

    /// Keeps a sync engine's own place in iCloud's changes. Nothing on the screens, the alarms or
    /// the watch comes from it, so unlike `applySync` it sets nothing else going: an open app
    /// fetches every minute, and each fetch can move it (`25-sync-fixes.md`).
    func keepSyncState(_ state: Data?, for key: String) {
        guard data.syncState[key] != state else { return }
        data.syncState[key] = state
        save()
    }

    /// Waits for every save asked for so far, holding up the main thread. For tests, and the
    /// speed check.
    func waitForSaves() {
        writer?.flush()
    }

    /// Waits until the file holds every change made so far, without holding up the main thread.
    /// Siri's actions and the widgets' buttons wait for it before they return, as the widgets
    /// read the file then (`QuickFeedRunner.settle`; Codex's review, 5).
    func saved() async {
        await writer?.written()
    }

    /// Tests only: makes every background write wait `seconds`, so a test can tell a change
    /// written at once from one written in the background.
    func slowBackgroundWritesForTests(by seconds: TimeInterval) {
        writer?.slowDown(by: seconds)
    }

    /// Tests only: background writes wait until `releaseBackgroundWritesForTests`; a change
    /// written at once still goes.
    func holdBackgroundWritesForTests() {
        writer?.hold()
    }

    func releaseBackgroundWritesForTests() {
        writer?.release()
    }

    /// Writes a change: at once when losing it could make an alarm later after a restart
    /// (`HouseholdData.mustBeSavedAtOnce`; Codex's review, 1), otherwise on the writer's thread.
    private func save(before: HouseholdData) {
        if data.mustBeSavedAtOnce(after: before) { saveNow() } else { save() }
    }

    /// Writes the household before returning, after any write still under way. A write that
    /// fails keeps the change, as `change` always has (a feed is never held back), and says so.
    private func saveNow() {
        guard canSave, let writer else { return }
        revision += 1
        do {
            try writer.writeNow(data)
            publish(data, revision: revision)
        } catch {
            problem = "Couldn't save on this phone: \(error.localizedDescription)"
            failedRevision = revision
        }
    }

    /// Writes the household on the writer's thread. The app asks iOS for time to finish it, so a
    /// change made just before the phone locks, or by Siri with the app closed, is still written.
    /// The time is given back when the write is done, or when iOS ends it (`BackgroundTask`;
    /// Codex's review, 4).
    private func save() {
        guard canSave, let writer else { return }
        revision += 1
        let time = BackgroundTask(name: "Saving the household file")
        writer.write(data, revision: revision) { [weak self] outcome in
            // Only a write of its own says anything: one a newer write covered has no number, and
            // that newer write gives its own answer (Codex's second review).
            if let written = outcome.written, let revision = outcome.revision {
                if let error = outcome.error {
                    self?.failed(error, revision: revision)
                } else {
                    self?.publish(written, revision: revision)
                }
            }
            time.end()
        }
    }

    /// Shows a failed background write, unless a newer save has reached the file since: the
    /// file then holds every change, and the message would be wrong (Codex's second review).
    private func failed(_ error: any Error, revision: Int) {
        guard revision > publishedRevision else { return }
        problem = "Couldn't save on this phone: \(error.localizedDescription)"
        failedRevision = revision
    }

    /// Tells the widgets the file holds `written`, unless a newer save has told them already: an
    /// older write's answer can reach the main thread after a newer one written at once, and the
    /// widgets must never be left thinking the file holds the older one (Codex's review, 3).
    private func publish(_ written: HouseholdData, revision: Int) {
        guard revision > publishedRevision else { return }
        publishedRevision = revision
        if let failedRevision, revision > failedRevision {
            problem = nil
            self.failedRevision = nil
        }
        onSaved?(written)
    }
}
