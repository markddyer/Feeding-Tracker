import Foundation

// Logging a feed for the other parent as for yourself (Parent A, 23 Dec 2026,
// `docs/planning/27-the-other-parents-feed.md`, OF1 B and OF2 B): either phone, and either watch,
// changes a running feed whoever started it (its side, its one bottle with the made-up amount,
// Stop · discard), and either one's Finish asks the details. Start feed can start a feed for the
// other parent ("For Sam"), saved with them as its "done by". When both phones change the same
// feed's details in the same moment, the later change wins, as for any other entry (OF2 B).

extension Event {
    /// Whose feed this is, for the screens: the parent it was started for ("For Sam" at Start
    /// feed, or a bottle-only phone's "Breastfeed (Sam)"), or a "done by" saved since, else the
    /// parent who started it. "Who did what" counts it by `WhoDidIt`, which also follows "Who
    /// breastfeeds?" for a feed with no "done by".
    public var feeder: MemberID { doneBy ?? loggedBy }
}

extension EventSnapshot {
    /// The other parent has answered this finished feed's details since it ended: a side or a
    /// bottle, with every bottle's amount in. Finish asks on the phone it was tapped on and offers
    /// the same on the other parent's, so the first answer closes both panels.
    /// A panel already open goes by `detailsStamp` changing instead, so it doesn't compare clocks.
    public func detailsAnswered(byOtherThan me: MemberID) -> Bool {
        guard event.isLiveFeed, let endedAt = event.endedAt, detailsGiven, let stamp = detailsStamp,
              stamp.by != me else { return false }
        // Finish itself stamps the details as it closes a running side, at the feed's end.
        return stamp.at.timeIntervalSince(endedAt) > 1
    }

    /// The latest change of the feed's sides or bottles, and who made it.
    public var detailsStamp: FieldStamp? {
        [EventField.breast, .bottles].compactMap { payload?.stamp($0) }.max { $0.at < $1.at }
    }

    /// It has a side or a bottle, and every bottle's amount.
    public var detailsGiven: Bool {
        guard let details = payload?.feed else { return false }
        return !(details.breast.isEmpty && details.bottles.isEmpty) && details.bottles.allSatisfy { $0.ml != nil }
    }
}

extension HouseholdData {
    /// Stop · discard: removes a feed only while it still runs. The other parent may have finished
    /// it while the question was open, or before a watch's tap arrived; it then stays, as only
    /// History removes a finished feed. False when nothing was removed.
    @discardableResult
    public mutating func discardRunningFeed(_ id: String, by member: MemberID, now: Date) -> Bool {
        guard let feed = events[id]?.event, feed.isLiveFeed, feed.deletedAt == nil, feed.endedAt == nil else { return false }
        return discardFeed(id, by: member, now: now)
    }
}
