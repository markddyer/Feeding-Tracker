import Foundation

// The made-up amount asked at the start of a bottle feed (`docs/planning/21-made-up-at-start.md`,
// MU1 to MU3): Home's Start feed, the watch's start and Siri's "Start a feed" ask it before the feed
// starts, and Finish then asks only "Any left in the bottle?". The stored rule is `startFeed`'s
// `madeUp` (`HouseholdData.swift`) and the watch's `start` and `addBottle` taps; this file holds
// Siri's quick start with an amount. It is here, not beside `quickStartFeed` in `Insights/`, so the
// AI parts' folders don't change (the model tests' rule in `CLAUDE.md`).

/// How long the made-up wheel before a start waits (the phone's panel and the watch's screen), as
/// the watch face's milk question (`WatchFaceStart.questionLifetime`). Unanswered, it goes and no
/// feed starts: a Start tapped long after the milk would log the feed late and move the alarms
/// later (outside review of `21-made-up-at-start.md`, 2). Within it, a late Start is at most this late.
public enum StartAmountQuestion {
    public static let lifetime: TimeInterval = WatchFaceStart.questionLifetime

    /// Whether a question opened at `openedAt` may still start a feed at `now`. One dated ahead of
    /// now (a clock set back) has gone too.
    public static func isOpen(openedAt: Date, now: Date) -> Bool {
        let age = now.timeIntervalSince(openedAt)
        return age >= -60 && age < lifetime
    }
}

extension HouseholdData {
    /// "Start feed" from Siri with the bottle's made-up amount, or on a side
    /// (`22-milk-type-at-start.md`, MT2 A), as `quickStartFeed`: nothing happens while a feed runs,
    /// and the start is sent at once (no Undo bar outside the app). An amount that doesn't fit
    /// starts the bottle with none, so Finish asks both. A bottle wins over a side.
    public mutating func quickStartFeed(babyID: String, bottle: MilkKind?, madeUp: Int?, side: BreastSide? = nil,
                                        by member: MemberID, timeZoneID: String, now: Date) -> QuickFeedResult {
        if let running = feedInProgress(babyID: babyID) { return .alreadyRunning(running) }
        let id = startFeed(babyID: babyID, side: bottle == nil ? side : nil, bottle: bottle,
                           madeUp: bottle == nil ? nil : madeUp, by: member, timeZoneID: timeZoneID, now: now)
        events[id]?.uploadNotBefore = nil
        return .started(id: id, at: now, bottle: bottle)
    }

    /// A bottle on the running feed, with its made-up amount when one was asked (the phone's Bottle
    /// during a breastfeed, MU1): as the watch's `addBottle`, only while the feed has none. Either
    /// parent's phone adds it, whoever started the feed (`OthersFeed.swift`). Returns the bottle's
    /// ID, or nil when nothing changed.
    @discardableResult
    public mutating func addRunningBottle(_ feedID: String, bottleID: String = UUID().uuidString, milk: MilkKind,
                                          madeUp: Int?, by member: MemberID, now: Date) -> String? {
        guard let feed = events[feedID]?.snapshot, feed.event.isLiveFeed, feed.event.deletedAt == nil,
              feed.event.endedAt == nil,
              (feed.payload?.feed?.bottles ?? []).isEmpty else { return nil }
        let changed = edit(feedID, by: member, now: max(now, feed.event.startedAt)) { snapshot in
            var details = snapshot.payload?.feed ?? FeedDetails()
            details.bottles.append(Bottle(id: bottleID, milk: milk, madeUpML: BottleAmounts.madeUp(madeUp)))
            snapshot.payload?.feed = details
        }
        return changed ? bottleID : nil
    }
}
