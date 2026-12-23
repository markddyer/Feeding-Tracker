import Foundation

// Time off the parents give each other (`docs/planning/26-time-off.md`, Parent A, 23 Dec 2026):
// booked ahead or logged afterwards, by the full day, the half day or certain hours.
//
// Kept as Setting records, as the night asks are (`NightAsk`), never as events: so the alarms,
// History, the AI's facts and the spreadsheet never see it, and an older build keeps and ignores
// it. `reconcile` never reads it: time off changes nothing about who is alerted.
//
// The later save of a record wins when both phones changed it, so what must not be lost to the
// other phone's change has a record of its own: a removal, and the answer to an ask. Both belong to
// the exact time the entry had (`setAt`): new words never bring a removed entry back, an old answer
// never replaces a new one, and neither touches a new time the other phone has set meanwhile.

/// Which part of the day an entry is (TO4 B): a full day is 14 hours, each half 7. Open, so a part
/// a newer build adds is kept; it reads as certain hours.
public struct TimeOffPart: RawRepresentable, Hashable, Sendable, Codable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }

    public static let fullDay: TimeOffPart = "fullDay"
    public static let morning: TimeOffPart = "morning"
    public static let afternoon: TimeOffPart = "afternoon"
    public static let hours: TimeOffPart = "hours"
    /// The parts the form offers, in its order.
    public static let known: [TimeOffPart] = [.fullDay, .morning, .afternoon, .hours]

    /// The day's times: full day 07:00 to 21:00, the halves meeting at 14:00.
    public static let dayStart = TimeOfDay(hour: 7)!
    public static let midday = TimeOfDay(hour: 14)!
    public static let dayEnd = TimeOfDay(hour: 21)!

    /// The part's own times; nil for certain hours.
    public var times: (start: TimeOfDay, end: TimeOfDay)? {
        switch self {
        case .fullDay: (Self.dayStart, Self.dayEnd)
        case .morning: (Self.dayStart, Self.midday)
        case .afternoon: (Self.midday, Self.dayEnd)
        default: nil
        }
    }

    /// The moments the part covers on `day`, on the household's clock.
    public func span(on day: PlainDate, in timeZone: TimeZone) -> (start: Date, end: Date)? {
        times.map { (day.moment(at: $0.start, in: timeZone), day.moment(at: $0.end, in: timeZone)) }
    }
}

extension TimeOfDay {
    /// What the clock shows at `moment` in `timeZone`.
    public init(_ moment: Date, in timeZone: TimeZone) {
        self = WallClock.reading(moment, in: timeZone).time
    }
}

extension PlainDate {
    /// The moment `time` shows on the clock on this date in `timeZone`. Where a clock change skips
    /// that time it is the next one there is; where it comes twice, the first.
    public func moment(at time: TimeOfDay, in timeZone: TimeZone) -> Date {
        let parts = DateComponents(year: year, month: month, day: day, hour: time.hour, minute: time.minute)
        return WallClock.calendar(timeZone).date(from: parts) ?? firstMoment(in: timeZone)
    }

    /// The first day of this date's month.
    public var monthStart: PlainDate { adding(days: 1 - day) }

    /// The first day of the month `months` away.
    public func addingMonths(_ months: Int) -> PlainDate {
        let index = year * 12 + (month - 1) + months
        return PlainDate(julianDay: PlainDate.julianDay(year: index / 12, month: index % 12 + 1, day: 1))
    }
}

/// What a parent fills in: who is off, when, and what for.
public struct TimeOffDraft: Hashable, Sendable {
    /// "What for?" is a few words, never an essay.
    public static let wordsLimit = 60

    public var member: MemberID
    public var part: TimeOffPart
    public var start: Date
    public var end: Date
    public var what: String?

    public init(member: MemberID, part: TimeOffPart, start: Date, end: Date, what: String? = nil) {
        self.member = member
        self.part = part
        self.start = start
        self.end = end
        self.what = what
    }

    /// The words as saved: no spaces round them, none when empty, never over the limit.
    var savedWords: String? {
        let words = (what ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? nil : String(words.prefix(Self.wordsLimit))
    }
}

/// One entry. A removed one keeps its record, so the other phone hears of it.
public struct TimeOff: Hashable, Sendable, Codable, Identifiable {
    public var id: String
    /// The parent who is off.
    public var member: MemberID
    public var part: TimeOffPart
    /// Moments, not a day and a part: a later change of the day's hours never recounts them.
    public var start: Date
    public var end: Date
    public var what: String?
    /// Who set the time as it is now, and when: an answer belongs to that.
    public var setBy: MemberID
    public var setAt: Date
    /// True when the other parent has to say yes first (TO3 B).
    public var asks: Bool
    /// Who removed it, and when; nil while it stands. Read from its own record (`TimeOffRemoval`),
    /// never saved here.
    public var removedBy: MemberID?
    public var removedAt: Date?

    public var isRemoved: Bool { removedAt != nil }

    /// What the form opens with.
    public var draft: TimeOffDraft { TimeOffDraft(member: member, part: part, start: start, end: end, what: what) }
}

/// That an entry was removed, as it was set then.
public struct TimeOffRemoval: Hashable, Sendable, Codable {
    public var id: String
    /// The `TimeOff.setAt` it removes: a time set later stands.
    public var setAt: Date
    public var by: MemberID
    public var at: Date
    /// False after Undo.
    public var removed: Bool
}

/// The other parent's answer to one ask.
public struct TimeOffReply: Hashable, Sendable, Codable {
    public var id: String
    /// The `TimeOff.setAt` it answers: an answer never counts for a time set later.
    public var setAt: Date
    public var by: MemberID
    /// Nil after Undo: the ask waits again.
    public var yes: Bool?
    public var repliedAt: Date
}

public enum TimeOffStatus: Hashable, Sendable {
    /// Booked, given, or logged: it counts.
    case agreed
    /// The other parent hasn't answered.
    case waiting
    /// "Not then".
    case declined
}

/// An entry with where it stands.
public struct TimeOffEntry: Hashable, Sendable, Identifiable {
    public var timeOff: TimeOff
    public var status: TimeOffStatus

    public var id: String { timeOff.id }
    public var member: MemberID { timeOff.member }

    /// The time passed with no answer: "Did it happen?"
    public func passedUnanswered(at now: Date) -> Bool { status == .waiting && timeOff.end <= now }
}

/// Something about time off that this phone tells its parent with an ordinary notification.
public enum TimeOffNews: Hashable, Sendable {
    /// The other parent asks this one to cover.
    case asked(TimeOff)
    /// The other parent's answers to this one's ask.
    case agreed(TimeOff)
    case declined(TimeOff)
    /// The other parent booked this one time off.
    case given(TimeOff)
    /// The other parent removed agreed time off that was still to come.
    case removed(TimeOff)

    public var timeOff: TimeOff {
        switch self {
        case .asked(let off), .agreed(let off), .declined(let off), .given(let off), .removed(let off): off
        }
    }

    public static let idPrefix = "timeOff-"

    /// Stable for one time asked for and one outcome, so each is told once. Also the
    /// notification's ID.
    public var id: String {
        let base = "\(Self.idPrefix)\(timeOff.id)-\(timeOff.setAt.timeOffMilliseconds)"
        switch self {
        case .asked: return "\(base)-asked"
        case .agreed: return "\(base)-agreed"
        case .declined: return "\(base)-declined"
        case .given: return "\(base)-given"
        case .removed(let off): return "\(base)-removed-\((off.removedAt ?? off.setAt).timeOffMilliseconds)"
        }
    }

    /// The entry a notification is about, from its ID; nil for any other notification.
    public static func entryID(_ notificationID: String) -> String? {
        guard notificationID.hasPrefix(idPrefix) else { return nil }
        let parts = notificationID.dropFirst(idPrefix.count).split(separator: "-", omittingEmptySubsequences: false)
        let ending = parts.dropLast().last == "removed" ? 3 : 2
        guard parts.count > ending else { return nil }
        return parts.dropLast(ending).joined(separator: "-")
    }
}

private extension Date {
    /// Records keep times in milliseconds: asks and answers are matched on whole ones (`NightAsk`).
    var timeOffMilliseconds: Int64 { Int64((timeIntervalSince1970 * 1000).rounded()) }
}

extension SettingKey {
    static let timeOffPrefix = "timeOff-"
    /// One entry (`TimeOff`).
    public static func timeOff(_ id: String) -> String { timeOffPrefix + id }
    /// That it was removed (`TimeOffRemoval`): one record for each time it was set to.
    public static func timeOffRemoval(of off: TimeOff) -> String { "timeOffRemoved-\(off.id)-\(off.setAt.timeOffMilliseconds)" }
    /// The other parent's answer to it (`TimeOffReply`): one record for each time asked for.
    public static func timeOffReply(to off: TimeOff) -> String { "timeOffReply-\(off.id)-\(off.setAt.timeOffMilliseconds)" }
}

extension HouseholdData {
    // MARK: Reading

    /// Every entry this version can read, removed ones too.
    private var timeOffRecords: [TimeOff] {
        plainRecords(of: .setting).filter { $0.name.hasPrefix(SettingKey.timeOffPrefix) }.compactMap { record in
            PayloadCoder.decode(SettingPayload<TimeOff>.self, from: record.payload)?.value
        }
        // A broken entry (its end before its start) would count backwards.
        .filter { $0.end > $0.start }
        .map(withRemoval)
    }

    public func timeOff(_ id: String) -> TimeOff? { setting(TimeOff.self, SettingKey.timeOff(id)).map(withRemoval) }

    private func withRemoval(_ off: TimeOff) -> TimeOff {
        var off = off
        let removal = setting(TimeOffRemoval.self, SettingKey.timeOffRemoval(of: off)).flatMap { $0.removed ? $0 : nil }
        off.removedBy = removal?.by
        off.removedAt = removal?.at
        return off
    }

    /// The answer that belongs to this exact time, from the parent who isn't off.
    private func timeOffReply(to off: TimeOff) -> TimeOffReply? {
        setting(TimeOffReply.self, SettingKey.timeOffReply(to: off)).flatMap {
            $0.setAt.timeOffMilliseconds == off.setAt.timeOffMilliseconds && $0.by != off.member && $0.yes != nil ? $0 : nil
        }
    }

    public func timeOffStatus(_ off: TimeOff) -> TimeOffStatus {
        guard off.asks else { return .agreed }
        switch timeOffReply(to: off)?.yes {
        case true?: return .agreed
        case false?: return .declined
        case nil: return .waiting
        }
    }

    /// Every entry that stands, earliest first.
    public var timeOffEntries: [TimeOffEntry] {
        timeOffRecords.filter { !$0.isRemoved }
            .map { TimeOffEntry(timeOff: $0, status: timeOffStatus($0)) }
            .sorted { ($0.timeOff.start, $0.timeOff.end, $0.id) < ($1.timeOff.start, $1.timeOff.end, $1.id) }
    }

    /// True once both parents have joined: before that nobody can be asked.
    private func hasOtherParent(than member: MemberID) -> Bool {
        plainRecords(of: .member).contains { $0.name != member.rawValue }
    }

    /// Whether saving this now asks the other parent (TO3 B): the parent who will be off set it, and
    /// some of it is still to come. The covering parent gives it; time gone by is only logged.
    public func timeOffAsks(_ draft: TimeOffDraft, by member: MemberID, now: Date) -> Bool {
        draft.member == member && draft.end > now && hasOtherParent(than: member)
    }

    /// How long after the time an answer is still told, so one that arrives late (no signal) is heard.
    static let lateAnswer: TimeInterval = 86_400

    /// What this phone should tell its parent. The phone keeps a note of what it told.
    public func timeOffNews(me: MemberID, now: Date) -> [TimeOffNews] {
        timeOffRecords.filter { $0.end > now - Self.lateAnswer }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }.compactMap { off in
            let status = timeOffStatus(off)
            let isOver = off.end <= now
            if isOver, off.isRemoved || off.member != me || off.setBy != me { return nil }
            if off.isRemoved {
                guard off.removedBy != me, status == .agreed else { return nil }
                // My own time off, or time I said yes to covering, or gave.
                return off.member == me || off.asks || off.setBy == me ? .removed(off) : nil
            }
            if off.member == me {
                if off.setBy != me { return off.asks ? nil : .given(off) }
                guard off.asks else { return nil }
                switch status {
                case .agreed: return .agreed(off)
                case .declined: return .declined(off)
                case .waiting: return nil
                }
            }
            return status == .waiting ? .asked(off) : nil
        }
    }

    /// The asks this parent has to answer: the badge on the tab, and the cards at its top.
    public static func timeOffToAnswer(_ entries: [TimeOffEntry], me: MemberID, now: Date) -> [TimeOffEntry] {
        entries.filter { $0.status == .waiting && $0.member != me && $0.timeOff.end > now }
    }

    /// This parent's asks turned down: the cards at the top of the tab, for as long as the answer is told.
    public static func timeOffTurnedDown(_ entries: [TimeOffEntry], me: MemberID, now: Date) -> [TimeOffEntry] {
        entries.filter { $0.status == .declined && $0.member == me && $0.timeOff.end > now - lateAnswer }
    }

    // MARK: Changing

    /// Books time off, or logs it afterwards. Returns nil when there is no time in it.
    @discardableResult
    public mutating func addTimeOff(_ draft: TimeOffDraft, id: String = UUID().uuidString, by member: MemberID, now: Date) -> TimeOff? {
        guard draft.end > draft.start else { return nil }
        let off = TimeOff(id: id, member: draft.member, part: draft.part, start: draft.start, end: draft.end,
                          what: draft.savedWords, setBy: member, setAt: now,
                          asks: timeOffAsks(draft, by: member, now: now))
        putSetting(off, key: SettingKey.timeOff(id), now: now)
        return off
    }

    /// What saving `draft` leaves, when the form opened with `opened`: only what this parent changed.
    /// A new time from the other phone, arrived while the form was open, stays under new words.
    public func timeOffMerging(_ draft: TimeOffDraft, opened: TimeOffDraft, into off: TimeOff) -> TimeOffDraft {
        var merged = off.draft
        if draft.savedWords != opened.savedWords { merged.what = draft.what }
        var (time, was) = (draft, opened)
        time.what = nil
        was.what = nil
        if time != was { (merged.member, merged.part, merged.start, merged.end) = (draft.member, draft.part, draft.start, draft.end) }
        return merged
    }

    /// Changes an entry. A new day, time or parent is set afresh, so it may ask again; new words
    /// never do, not even after a "Not then".
    @discardableResult
    public mutating func changeTimeOff(_ id: String, to draft: TimeOffDraft, opened: TimeOffDraft, by member: MemberID, now: Date) -> TimeOff? {
        guard var off = timeOff(id), !off.isRemoved else { return nil }
        let before = off
        let draft = timeOffMerging(draft, opened: opened, into: off)
        guard draft.end > draft.start else { return nil }
        let sameTime = off.member == draft.member && off.start == draft.start && off.end == draft.end
        off.what = draft.savedWords
        off.part = draft.part
        if !sameTime {
            off.member = draft.member
            off.start = draft.start
            off.end = draft.end
            off.setBy = member
            off.setAt = now
            off.asks = timeOffAsks(draft, by: member, now: now)
        }
        if off != before { putSetting(off, key: SettingKey.timeOff(id), now: now) }
        return off
    }

    /// Yes, or Not then. `shown` is the ask the parent read: if it has changed since, the tap does
    /// nothing, and the new ask shows. Nor once the time is over: then it is "Did this happen?".
    @discardableResult
    public mutating func answerTimeOff(_ shown: TimeOff, yes: Bool, by member: MemberID, now: Date) -> Bool {
        guard let off = timeOff(shown.id), !off.isRemoved, off.member != member, off.end > now, timeOffStatus(off) == .waiting,
              off.setAt.timeOffMilliseconds == shown.setAt.timeOffMilliseconds else { return false }
        putSetting(TimeOffReply(id: off.id, setAt: off.setAt, by: member, yes: yes, repliedAt: now),
                   key: SettingKey.timeOffReply(to: off), now: now)
        return true
    }

    /// Undo for an answer: the ask waits again.
    public mutating func takeBackTimeOffAnswer(to off: TimeOff, by member: MemberID, now: Date) {
        guard var reply = setting(TimeOffReply.self, SettingKey.timeOffReply(to: off)), reply.by == member, reply.yes != nil else { return }
        reply.yes = nil
        reply.repliedAt = now
        putSetting(reply, key: SettingKey.timeOffReply(to: off), now: now)
    }

    /// "It happened", for time that passed with no answer: from either parent. It then counts.
    public mutating func confirmTimeOff(_ id: String, by member: MemberID, now: Date) {
        guard var off = timeOff(id), !off.isRemoved, off.end <= now, timeOffStatus(off) == .waiting else { return }
        off.setBy = member
        off.setAt = now
        off.asks = false
        putSetting(off, key: SettingKey.timeOff(id), now: now)
    }

    /// Undo for `confirmTimeOff`: the entry as it was, unless it was changed on the other phone since.
    public mutating func takeBackTimeOffConfirm(_ before: TimeOff, now: Date) {
        guard let off = timeOff(before.id), !off.isRemoved, off.member == before.member, off.start == before.start,
              off.end == before.end else { return }
        var back = before
        back.what = off.what
        putSetting(back, key: SettingKey.timeOff(before.id), now: now)
    }

    public mutating func removeTimeOff(_ id: String, by member: MemberID, now: Date) {
        guard let off = timeOff(id), !off.isRemoved else { return }
        putSetting(TimeOffRemoval(id: id, setAt: off.setAt, by: member, at: now, removed: true),
                   key: SettingKey.timeOffRemoval(of: off), now: now)
    }

    /// Undo for `removeTimeOff`: the entry as it is now, with any change made on the other phone.
    public mutating func putBackTimeOff(_ id: String, now: Date) {
        guard let off = timeOff(id), var removal = setting(TimeOffRemoval.self, SettingKey.timeOffRemoval(of: off)),
              removal.removed else { return }
        removal.removed = false
        putSetting(removal, key: SettingKey.timeOffRemoval(of: off), now: now)
    }
}
