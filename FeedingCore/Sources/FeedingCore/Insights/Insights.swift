import Foundation

// What the home screen shows besides the time since the last feed: the suggested next side, the
// last 24 hours, and feeds both parents logged. None of it affects the alerts.

/// The side to suggest for the next feed: the other side from the last breast segment of the
/// most recent feed that used the breast. Feeds with only bottles are skipped, and so are pumping
/// sessions. Nil when no feed has used the breast. It is only ever a suggestion.
public func suggestedNextSide(_ snapshots: [EventSnapshot], babyID: String, now: Date) -> BreastSide? {
    let feeds = snapshots.filter { $0.event.isLiveFeed && $0.event.babyID == babyID && $0.event.startedAt <= now }
    let newestFirst = feeds.sorted { ($0.event.startedAt, $0.event.id) > ($1.event.startedAt, $1.event.id) }
    for snapshot in newestFirst {
        if let last = snapshot.payload?.feed?.breast.last {
            return last.side.other
        }
    }
    return nil
}

/// The amount of the most recent bottle of `milk` with an amount, or of any bottle when there is
/// none of that milk. Where the amount wheel starts, so the usual amount is a short turn away.
public func lastBottleAmount(_ snapshots: [EventSnapshot], babyID: String, milk: MilkKind) -> Int? {
    let feeds = snapshots.filter { $0.event.isLiveFeed && $0.event.babyID == babyID }
    let newestFirst = feeds.sorted { ($0.event.startedAt, $0.event.id) > ($1.event.startedAt, $1.event.id) }
    let bottles = newestFirst.flatMap { ($0.payload?.feed?.bottles ?? []).reversed() }.filter { $0.ml != nil }
    return (bottles.first { $0.milk == milk } ?? bottles.first)?.ml
}

/// Where the "How much made up?" wheel starts (Codex review of `18-feeds-per-kilo.md`, 4): the
/// most recent made-up amount of `milk`, or of any bottle; before any bottle has one, the last
/// amount taken, as the wheel started before.
public func lastMadeUpAmount(_ snapshots: [EventSnapshot], babyID: String, milk: MilkKind) -> Int? {
    let feeds = snapshots.filter { $0.event.isLiveFeed && $0.event.babyID == babyID }
    let newestFirst = feeds.sorted { ($0.event.startedAt, $0.event.id) > ($1.event.startedAt, $1.event.id) }
    let bottles = newestFirst.flatMap { ($0.payload?.feed?.bottles ?? []).reversed() }.filter { $0.madeUpML != nil }
    return (bottles.first { $0.milk == milk } ?? bottles.first)?.madeUpML
        ?? lastBottleAmount(snapshots, babyID: babyID, milk: milk)
}

/// Totals for a stretch of time, such as the last 24 hours. No targets and no verdicts.
public struct FeedSummary: Hashable, Sendable {
    public var feeds = 0
    /// Feeds with at least one breast segment.
    public var breastFeeds = 0
    public var expressedML = 0
    public var formulaML = 0
    public var pumpSessions = 0
    public var pumpedML = 0
    /// Feeds whose details this app version can't read. They count in `feeds` only.
    public var feedsWithoutDetails = 0

    public init() {}
}

/// Totals for events of `babyID` that started from `start` to `end`, both included. Deleted
/// events don't count.
public func summarise(_ snapshots: [EventSnapshot], babyID: String, from start: Date, to end: Date) -> FeedSummary {
    var summary = FeedSummary()
    for snapshot in snapshots {
        let event = snapshot.event
        guard event.deletedAt == nil, event.babyID == babyID, event.startedAt >= start, event.startedAt <= end else { continue }
        switch event.kind {
        case .feed:
            summary.feeds += 1
            guard let feed = snapshot.payload?.feed else {
                if snapshot.payload == nil { summary.feedsWithoutDetails += 1 }
                continue
            }
            if !feed.breast.isEmpty { summary.breastFeeds += 1 }
            summary.expressedML += feed.ml(of: .expressed)
            summary.formulaML += feed.ml(of: .formula)
        case .pump:
            // Counted once finished (`20-live-pumping.md`): a running pump has no amount yet.
            guard !event.isRunningPump(at: end) else { continue }
            summary.pumpSessions += 1
            summary.pumpedML += snapshot.payload?.pump?.totalML ?? 0
        default:
            break
        }
    }
    return summary
}

/// Two feeds that look like the same feed, logged once on each phone.
public struct DuplicatePair: Hashable, Sendable {
    /// The one shown: the one created first.
    public var kept: String
    /// The one folded into it. The app can undo this.
    public var duplicate: String
}

/// How close two feeds' starts must be to count as one feed logged twice.
public let duplicateWindow: TimeInterval = 5 * 60

/// Feeds of the same baby, starting within 5 minutes of each other and logged by different
/// parents. Each feed is in at most one pair; each is matched with the nearest candidate.
/// `confirmedDistinct` holds pairs of event IDs the parents said are two real feeds.
public func duplicateFeeds(_ events: [Event], confirmedDistinct: Set<Set<String>> = []) -> [DuplicatePair] {
    pairLoggedTwice(events.filter(\.isLiveFeed), confirmedDistinct: confirmedDistinct) { _, _ in true }
}

/// A sleep, nappy, medicine or bath logged once on each phone (engineering review of "who does
/// what", D11 C and D12 A): as feeds, the same kind and baby, starting within 5 minutes, logged by
/// different parents and not marked as two; and a nappy only with the same wee and poo, a
/// medicine only with the same name. An entry whose details can't be read never pairs.
public func duplicateCareEntries(_ snapshots: [EventSnapshot], confirmedDistinct: Set<Set<String>> = []) -> [DuplicatePair] {
    let details = Dictionary(snapshots.map { ($0.id, $0.payload) }, uniquingKeysWith: { first, _ in first })
    func alike(_ a: Event, _ b: Event) -> Bool {
        switch a.kind {
        case .nappy:
            guard let x = details[a.id]??.nappy, let y = details[b.id]??.nappy else { return false }
            return x.wee == y.wee && x.poo == y.poo
        case .medicine:
            guard let x = details[a.id]??.medicine?.name, let y = details[b.id]??.medicine?.name else { return false }
            let name = { (n: String) in n.trimmingCharacters(in: .whitespaces).lowercased() }
            return name(x) == name(y)
        case .sleep:
            // A running sleep and an ended one are not one sleep: hiding the running one would leave
            // Home saying "awake" while the baby sleeps (Codex review of the build, 21 Nov 2026).
            return (a.endedAt == nil) == (b.endedAt == nil)
        default:
            return true
        }
    }
    return [EventKind.sleep, .nappy, .medicine, .bath].flatMap { kind in
        pairLoggedTwice(snapshots.map(\.event).filter { $0.kind == kind && $0.deletedAt == nil },
                        confirmedDistinct: confirmedDistinct, alike: alike)
    }
}

/// The pairing both rules share: entries of one kind, starting within 5 minutes, by different
/// parents, matched with the nearest candidate; the one created first is kept.
private func pairLoggedTwice(_ entries: [Event], confirmedDistinct: Set<Set<String>>,
                             alike: (Event, Event) -> Bool) -> [DuplicatePair] {
    let feeds = entries.sorted { ($0.startedAt, $0.id) < ($1.startedAt, $1.id) }
    var matched: Set<String> = []
    var pairs: [DuplicatePair] = []
    for (index, feed) in feeds.enumerated() where !matched.contains(feed.id) {
        // The entries are in start order, so only those up to the window's end can pair: the
        // rest are never looked at (`24-faster-screens.md`; it was every later entry each time).
        let near = feeds[(index + 1)...].prefix { $0.startedAt.timeIntervalSince(feed.startedAt) <= duplicateWindow }
        let candidates = near.filter { other in
            !matched.contains(other.id)
                && other.babyID == feed.babyID
                && other.loggedBy != feed.loggedBy
                && other.startedAt.timeIntervalSince(feed.startedAt) <= duplicateWindow
                && !confirmedDistinct.contains([feed.id, other.id])
                && alike(feed, other)
        }
        guard let partner = candidates.min(by: {
            ($0.startedAt.timeIntervalSince(feed.startedAt), $0.id) < ($1.startedAt.timeIntervalSince(feed.startedAt), $1.id)
        }) else { continue }
        let firstCreated = (feed.createdAt, feed.id) <= (partner.createdAt, partner.id)
        pairs.append(DuplicatePair(kept: firstCreated ? feed.id : partner.id, duplicate: firstCreated ? partner.id : feed.id))
        matched.formUnion([feed.id, partner.id])
    }
    return pairs
}
