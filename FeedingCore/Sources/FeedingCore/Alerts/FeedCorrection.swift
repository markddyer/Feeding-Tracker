import Foundation

// The last feed moved to an earlier time, or deleted, on a phone with no signal, by the parent who
// is not on duty (the parents' choice A, 11 Dec 2026, `docs/planning/25-sync-fixes.md`). The phone
// on duty hasn't heard, so its alarms are still set from the later start; the phone that made the
// change was silent until the backup. Until iCloud has the change, that phone alerts as if on duty.

/// A live feed as iCloud may still hold it, while this phone's change to it waits: at most what the
/// other phone's alarms count from. On this phone only, and gone once the change is sent.
public struct FeedInICloud: Hashable, Sendable, Codable {
    public var babyID: String
    /// `Event.effectiveStart` of that copy, not limited to now.
    public var start: Date
    /// When a change to this entry last moved the baby's last feed to an earlier time on this phone.
    public var changedAt: Date?

    /// Nil when `event` isn't a live feed: no alarm counts from it.
    init?(_ event: Event, changedAt: Date? = nil) {
        guard event.isLiveFeed else { return nil }
        babyID = event.babyID
        start = event.effectiveStart(now: .distantFuture)
        self.changedAt = changedAt
    }
}

/// A baby's last feed, earlier on this phone than iCloud may still say.
public struct FeedCorrection: Hashable, Sendable {
    /// The later start the other phone may still count from.
    public var knownStart: Date
    /// When this phone made the change that moved its last feed.
    public var madeAt: Date?

    public init(knownStart: Date, madeAt: Date?) {
        self.knownStart = knownStart
        self.madeAt = madeAt
    }

    /// How long iCloud has to take the change before this phone speaks: with a signal it takes a
    /// second or two, and the off-duty phone then stays silent.
    public static let timeToSend: TimeInterval = 60
    /// An alert this soon after the change could pass while the alerts are being set.
    static let settingTakes: TimeInterval = 2
    /// A smaller move than this is left out: an alarm under a minute late is no gap.
    static let smallestMove: TimeInterval = 60

    /// True once the change has had its time to be sent and is still waiting, for Home's words.
    public func isLate(now: Date) -> Bool {
        guard let madeAt else { return true }
        return now.timeIntervalSince(madeAt) >= Self.timeToSend
    }

    /// When an alert only this rule asks for goes off: at its own time, or, when the change moved
    /// it into the past before the phone on duty had rung, as soon as iCloud has had its time. The
    /// same at every run, so it goes off once. A change made "later than now" means the clock was
    /// set back since: then only the alerts still to come are left.
    func due(_ date: Date, window: FeedWindowSettings, now: Date) -> Date {
        guard let madeAt, madeAt <= now, date <= madeAt.addingTimeInterval(Self.settingTakes),
              FeedWindow(lastFeedStart: knownStart, settings: window).closesAt > madeAt else { return date }
        return madeAt.addingTimeInterval(Self.timeToSend)
    }
}

extension StoredEvent {
    /// Keeps what iCloud may hold of a feed, as a change on this phone is made. `before` is the
    /// event before the change, and `event` already the one after it; `movesLastFeed` when the
    /// baby's last feed is at an earlier time because of it.
    mutating func noteFeedInICloud(before: Event, wasWaiting: Bool, movesLastFeed: Bool, now: Date) {
        let copy = FeedInICloud(before)
        // Waiting already, but past its undo window: it may have gone out with its answer lost. The
        // later of the two starts then counts: when unsure, alert too much.
        let mayHaveGone = uploadNotBefore.map { $0 <= now } ?? true
        if !wasWaiting {
            feedInICloud = copy
        } else if mayHaveGone, let copy, copy.start > (feedInICloud?.start ?? .distantPast) {
            feedInICloud = FeedInICloud(before, changedAt: feedInICloud?.changedAt)
        }
        if movesLastFeed { feedInICloud?.changedAt = now }
    }

    /// iCloud saved an earlier version of this entry, changed again since it was sent: the start it
    /// saved is the one the other phone gets. Whether that version was deleted isn't known here, so
    /// it counts as a live feed: too much, never too little.
    mutating func noteFeedSaved(_ saved: SavedStart) {
        var sent = event
        sent.startedAt = saved.start
        sent.deletedAt = nil
        feedInICloud = FeedInICloud(sent, changedAt: feedInICloud?.changedAt)
    }
}

extension HouseholdData {
    /// A tap on the watch made while the phone was out of reach keeps the tap's own time. The
    /// phone's alerts can follow a correction only from when it arrives, so its minute starts then
    /// (Codex's second review, 2).
    public mutating func correctionsArrived(since before: HouseholdData, now: Date) {
        for (id, stored) in events {
            guard let changedAt = stored.feedInICloud?.changedAt, changedAt < now,
                  before.events[id]?.feedInICloud?.changedAt != changedAt else { continue }
            events[id]?.feedInICloud?.changedAt = now
        }
    }

    /// The babies whose last feed this phone has moved earlier, or deleted, by a minute or more,
    /// in a change iCloud doesn't have yet (`reconcile`'s `corrections`).
    public func feedCorrections(now: Date) -> [String: FeedCorrection] {
        let waiting = events.values.filter(\.needsUpload).compactMap(\.feedInICloud)
        guard !waiting.isEmpty else { return [:] }
        let events = allEvents
        var result: [String: FeedCorrection] = [:]
        for (baby, feeds) in Dictionary(grouping: waiting, by: \.babyID) {
            // With no feed left there is no window, and nothing to alert about.
            guard let latest = events.latestFeedStart(babyID: baby, now: now) else { continue }
            let later = feeds.filter { min($0.start, now).timeIntervalSince(latest) >= FeedCorrection.smallestMove }
            guard let known = later.map(\.start).max() else { continue }
            result[baby] = FeedCorrection(knownStart: min(known, now), madeAt: later.compactMap(\.changedAt).max())
        }
        return result
    }
    /// True when Home should say that this phone alerts as if on duty because a correction waits:
    /// it has waited its minute, and its next alert falls in a night the other parent has. By day
    /// both phones alert, so there is nothing to say.
    public func correctionRings(babyID: String, me: MemberID, now: Date) -> Bool {
        guard let correction = feedCorrections(now: now)[babyID], correction.isLate(now: now) else { return false }
        let settings = householdSettings
        guard settings.window.alertsEnabled, let start = allEvents.latestFeedStart(babyID: babyID, now: now) else { return false }
        let closesAt = FeedWindow(lastFeedStart: start, settings: settings.window).closesAt
        guard let next = [closesAt, closesAt.addingTimeInterval(followUpDelay)].first(where: { $0 > now }),
              case .night(let night) = settings.dayHours.period(at: next, in: settings.timeZone) else { return false }
        return householdState.roster(for: me).onDuty(night: night) != me
    }
}
