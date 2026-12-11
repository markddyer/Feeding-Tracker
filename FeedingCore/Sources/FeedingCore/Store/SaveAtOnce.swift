import Foundation

extension HouseholdData {
    /// True when this household must be in the phone's file before anything else happens, because
    /// it changed from `before` in a way the alarms read (`docs/planning/24-faster-screens.md`,
    /// Codex's reviews of the background save). The app writes most changes on a thread of its
    /// own; if it stopped before such a write, the file would still hold `before`, and the alarms
    /// set from it at the next launch could differ from the ones set from this, later or not at
    /// all: a lost first feed leaves no alarm, and a lost later feed can move an alarm across the
    /// night's start, from a phone's own alarm to the later backup.
    ///
    /// So every change to what `reconcile` reads is written at once: a feed added, deleted,
    /// discarded or put back, made another kind or moved to another baby, or its start moved
    /// either way (`Event.effectiveStart`: its own time, or an earlier one when a phone's clock ran
    /// fast); and any change to the settings, the rota, the night claims, the "seen it" answers or
    /// the members. A feed's end or details, and every other kind of entry, are written in the
    /// background: the alarms never read them.
    public func mustBeSavedAtOnce(after before: HouseholdData) -> Bool {
        if plainRecords != before.plainRecords { return true }
        if waitingForICloudSince != before.waitingForICloudSince { return true }
        for (id, stored) in before.events where stored.event.isLiveFeed {
            let old = stored.event
            guard let new = events[id]?.event, new.isLiveFeed, new.babyID == old.babyID else { return true }
            if new.effectiveStart(now: .distantFuture) != old.effectiveStart(now: .distantFuture) { return true }
        }
        // A feed that is new, or live again: the check above has matched every feed that was live.
        for (id, stored) in events where stored.event.isLiveFeed {
            if before.events[id]?.event.isLiveFeed != true { return true }
        }
        // A correction that waits to be sent, made or changed (by a merge, say), or sent now: this
        // phone alerts as if on duty because of it (`FeedCorrection`).
        return feedCorrections(now: .distantFuture) != before.feedCorrections(now: .distantFuture)
    }
}
