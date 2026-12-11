import Foundation

/// One logged event, as stored in the CloudKit `Event` record.
///
/// The top-level fields are stored unencrypted so `reconcile` can read them. The details (sides,
/// bottles, ml, the note) are in `payload`, which CloudKit encrypts. `reconcile` never decodes
/// `payload`, so a feed still counts when its payload can't be read or comes from a newer app.
public struct Event: Hashable, Sendable, Identifiable, Codable {
    public var id: String
    public var babyID: String
    public var kind: EventKind
    public var startedAt: Date
    public var endedAt: Date?
    /// The time zone of the phone that logged it, for showing local times in the history.
    public var timeZoneID: String
    public var loggedBy: MemberID
    public var createdAt: Date
    public var modifiedAt: Date
    /// Set when the event is deleted. Deletes hide the event; they never remove the record.
    public var deletedAt: Date?
    public var schemaVersion: Int
    /// The encoded details. Encrypted by CloudKit.
    public var payload: Data? {
        didSet { memo.reset() }
    }
    /// When the server created the record (`CKRecord.creationDate`). Nil until it has uploaded.
    public var serverCreatedAt: Date?
    /// The start iCloud last saved for this entry and when it saved it, by iCloud's clock. Only on
    /// this phone (worked out from `CKRecord.modificationDate`, never a record field). Nil until it
    /// has uploaded or been fetched, and on entries an older build put in the file.
    public var savedStart: SavedStart?
    /// Who did it, when a parent chose (`docs/planning/09-who-does-what.md`, R2). Nil means the
    /// starting rule decides (`WhoDidIt`). An encrypted record field (engineering review E1);
    /// `reconcile` never reads it. Never cleared once set; its stamp is in the payload.
    public var doneBy: MemberID?
    /// The ending a sleep's `endedAt` belongs to (engineering review, D8 A): one ID per Woke up
    /// tap, shared by every sleep it ends, and "feed:<feed ID>" when a feed ended it. Merged with
    /// `endedAt` as one field. Nil while the sleep runs, and on sleeps ended before this build.
    public var wakeID: String?
    /// Who got up when a sleep ended (R3), and the ending it was given for (`gotUpFor`, an
    /// `endingID`). Merged as one field. A "got up" for another ending is ignored (`validGotUp`).
    public var gotUpBy: MemberID?
    public var gotUpFor: String?
    /// The details, unpacked the first time they are read and kept (`PayloadMemo`). Not in the
    /// file, the record or a comparison: `CodingKeys` leaves it out.
    private var memo = PayloadMemo()

    /// The fields the file holds: every stored field except the memo, under the same names as
    /// before it was added, so the file reads and writes exactly as it did (`24-faster-screens.md`).
    private enum CodingKeys: String, CodingKey {
        case id, babyID, kind, startedAt, endedAt, timeZoneID, loggedBy, createdAt, modifiedAt, deletedAt
        case schemaVersion, payload, serverCreatedAt, savedStart, doneBy, wakeID, gotUpBy, gotUpFor
    }

    /// The details, unpacked once and kept while the payload stays the same. Nil when the payload
    /// is missing, can't be read, or came from a newer app version.
    public var decodedPayload: EventPayload? { memo.payload(for: payload) }

    public init(
        id: String,
        babyID: String,
        kind: EventKind,
        startedAt: Date,
        endedAt: Date? = nil,
        timeZoneID: String,
        loggedBy: MemberID,
        createdAt: Date,
        modifiedAt: Date,
        deletedAt: Date? = nil,
        schemaVersion: Int = 1,
        payload: Data? = nil,
        serverCreatedAt: Date? = nil,
        savedStart: SavedStart? = nil,
        doneBy: MemberID? = nil,
        wakeID: String? = nil,
        gotUpBy: MemberID? = nil,
        gotUpFor: String? = nil
    ) {
        self.id = id
        self.babyID = babyID
        self.kind = kind
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.timeZoneID = timeZoneID
        self.loggedBy = loggedBy
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.deletedAt = deletedAt
        self.schemaVersion = schemaVersion
        self.payload = payload
        self.serverCreatedAt = serverCreatedAt
        self.savedStart = savedStart
        self.doneBy = doneBy
        self.wakeID = wakeID
        self.gotUpBy = gotUpBy
        self.gotUpFor = gotUpFor
    }

    /// The ending a sleep's "got up" binds to, and the key that groups the sleeps of one wake-up:
    /// its wake-up ID (or, for a sleep ended before wake-up IDs existed, one made from its own ID)
    /// with its end time. So an end changed by an older build, which keeps the wake-up ID but
    /// knows nothing of it, leaves the old "got up" and the old wake-up behind; this build moves
    /// them with an end it changes (`keepSleepEnding`). Nil while it runs (Codex review of the
    /// build, 21 Nov 2026).
    public var endingID: String? {
        guard let endedAt else { return nil }
        return "\(wakeID ?? "end:\(id)"):\(Int64((endedAt.timeIntervalSince1970 * 1000).rounded()))"
    }

    /// The stored "got up", when it belongs to this ending; nil otherwise (engineering review, D8 A).
    public var validGotUp: MemberID? {
        guard let endingID, gotUpFor == endingID else { return nil }
        return gotUpBy
    }

    /// How far a phone's clock may be ahead of iCloud's before it counts as running fast.
    public static let serverClockAllowance: TimeInterval = 60

    /// The start time the alerts are measured from, and the one Home, the widgets and the watch
    /// show. It is `startedAt`, except where a phone's clock ran fast (`25-sync-fixes.md`):
    ///
    /// - The phone that logged it was ahead of iCloud (`createdAt` against `serverCreatedAt`): the
    ///   start moves back by as much as that phone was ahead.
    /// - The start is later than the moment iCloud saved it (`savedStart`): nothing can start after
    ///   it was saved, so it counts from that moment plus one minute.
    /// - It is never later than `now`.
    ///
    /// All three only move a start earlier, so a fast clock can never make an alert late. A start a
    /// parent moves later by hand is kept: until 11 Dec 2026 it was held at the time the entry was
    /// first uploaded, so Home and the alarms stayed on the old start while History showed the new.
    public func effectiveStart(now: Date) -> Date {
        var start = startedAt
        if let serverCreatedAt {
            let ahead = createdAt.timeIntervalSince(serverCreatedAt) - Event.serverClockAllowance
            if ahead > 0 { start = start.addingTimeInterval(-ahead) }
        }
        // Only for the start iCloud saved: one changed on this phone since then waits for its own.
        if let savedStart, savedStart.isFor(startedAt) {
            start = min(start, savedStart.at.addingTimeInterval(Event.serverClockAllowance))
        }
        return min(start, now)
    }

    /// True for a feed that hasn't been deleted.
    public var isLiveFeed: Bool { kind == .feed && deletedAt == nil }
}

/// A start as iCloud saved it: which one, and when (`Event.savedStart`).
public struct SavedStart: Hashable, Sendable, Codable {
    public var start: Date
    /// iCloud's clock, never a phone's.
    public var at: Date

    public init(start: Date, at: Date) {
        self.start = start
        self.at = at
    }

    /// True when this is about `start`. iCloud keeps dates to the millisecond, so the same start
    /// can differ by less than that.
    func isFor(_ start: Date) -> Bool { abs(self.start.timeIntervalSince(start)) < 0.01 }

    /// The earliest known save of `start`, if any of `known` is about it.
    static func of(_ start: Date, in known: [SavedStart?]) -> SavedStart? {
        known.compactMap { $0 }.filter { $0.isFor(start) }.min { $0.at < $1.at }
    }

    /// `new`, or the earlier save of the same start that this phone already knows. A later save
    /// that changed only the details must not make the start's own limit later.
    static func keeping(_ known: SavedStart?, _ new: SavedStart?) -> SavedStart? {
        guard let new else { return known }
        guard let known, known.isFor(new.start), known.at < new.at else { return new }
        return known
    }
}

extension Collection where Element == Event {
    /// The latest effective start of a live feed for `babyID`, or nil when there is none.
    public func latestFeedStart(babyID: String, now: Date) -> Date? {
        lazy.filter { $0.isLiveFeed && $0.babyID == babyID }.map { $0.effectiveStart(now: now) }.max()
    }
}
