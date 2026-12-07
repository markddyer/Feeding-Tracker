import FeedingCore
import Foundation

/// Writes the household file away from the main thread (`docs/planning/24-faster-screens.md`), so
/// a tap or a change from iCloud never makes the screens and wheels wait for a save. One write at
/// a time, in the order asked; when changes come faster than the writes, only the newest waiting
/// one is written, as it holds the others. Every write is the whole file at once
/// (`HouseholdFile.save`), so a stop part-way leaves the file before or after, never half.
final class HouseholdFileWriter: @unchecked Sendable {
    /// What a write did: the household written and its number (`revision`; nil when a newer
    /// write had already covered this one), and the error when it failed.
    struct Outcome: Sendable {
        var written: HouseholdData?
        var revision: Int?
        var error: (any Error)?
    }

    private let url: URL
    private let options: Data.WritingOptions
    private let queue = DispatchQueue(label: "household-file", qos: .userInitiated)
    private let lock = NSLock()
    /// The newest household waiting to be written, with its number. Guarded by `lock`.
    private var waiting: (household: HouseholdData, revision: Int)?
    /// The error of the last write, for a request a newer write covered. Only touched on `queue`.
    private var lastError: (any Error)?
    /// Tests only: how long each background write waits before it writes, so a test can tell a
    /// write made at once from one made in the background. Guarded by `lock`.
    private var delay: TimeInterval = 0
    /// Tests only: while true, background writes wait in `heldWrites` and start at `release`.
    /// A write made at once (`writeNow`) still goes, taking the household they wait with.
    /// Guarded by `lock`.
    private var held = false
    private var heldWrites: [@Sendable () -> Void] = []

    init(url: URL, options: Data.WritingOptions) {
        self.url = url
        self.options = options
    }

    /// Writes `household` soon, on the writer's own queue. `done` runs on the main thread once
    /// the file holds it or a newer one, once for every call. `revision` numbers it, so the store
    /// can tell an older write's answer from a newer one's (`HouseholdStore.publish`).
    func write(_ household: HouseholdData, revision: Int, done: @escaping @MainActor @Sendable (Outcome) -> Void) {
        let work: @Sendable () -> Void = { [self] in
            var outcome = Outcome(written: nil, revision: nil, error: lastError)
            if let next = takeWaiting() {
                let pause = lock.withLock { delay }
                if pause > 0 { Thread.sleep(forTimeInterval: pause) }
                outcome = Outcome(written: next.household, revision: next.revision, error: save(next.household))
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { done(outcome) } }
        }
        let start = lock.withLock {
            waiting = (household, revision)
            if held { heldWrites.append(work) }
            return !held
        }
        if start { queue.async(execute: work) }
    }

    /// Writes `household` now, after every write asked for before it, and returns once it is in
    /// the file. A household still waiting is written first, so if this one fails, the file holds
    /// the one before it, never an older one.
    func writeNow(_ household: HouseholdData) throws {
        try queue.sync {
            if let older = takeWaiting() { _ = save(older.household) }
            if let error = save(household) { throw error }
        }
    }

    /// Waits for every write asked for so far, holding up the thread (tests, and the speed check).
    func flush() {
        queue.sync {}
    }

    /// Waits for every write asked for so far, without holding up the thread: Siri's actions and
    /// the widgets' buttons wait for it, as the widgets read the file once they return.
    func written() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.async { done.resume() }
        }
    }

    /// Tests only: makes every background write wait `seconds` before it writes.
    func slowDown(by seconds: TimeInterval) {
        lock.withLock { delay = seconds }
    }

    /// Tests only: background writes wait until `release`, so a test can see that a change was
    /// not written in the background, with no race against the clock.
    func hold() {
        lock.withLock { held = true }
    }

    /// Tests only: starts the background writes held since `hold`, in order.
    func release() {
        let works = lock.withLock {
            held = false
            defer { heldWrites = [] }
            return heldWrites
        }
        works.forEach { queue.async(execute: $0) }
    }

    private func takeWaiting() -> (household: HouseholdData, revision: Int)? {
        lock.withLock {
            defer { waiting = nil }
            return waiting
        }
    }

    /// Writes one household; on the queue only.
    private func save(_ household: HouseholdData) -> (any Error)? {
        do {
            try HouseholdFile.save(household, to: url, options: options)
            lastError = nil
            return nil
        } catch {
            lastError = error
            return error
        }
    }
}
