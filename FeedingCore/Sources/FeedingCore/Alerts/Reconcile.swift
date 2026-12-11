import Foundation

/// One alert this phone should have scheduled.
public struct DesiredAlert: Hashable, Sendable {
    public enum Purpose: String, Hashable, Sendable, CaseIterable {
        /// The window opens: an optional gentle nudge.
        case windowOpens
        /// The window closes: the main alert, in this parent's chosen style.
        case windowCloses
        /// 10 minutes after the window closes, in the same style.
        case followUp
        /// After the window closes, if no feed has been logged: a loud alarm on both phones.
        case backup
    }

    public enum Mechanism: String, Hashable, Sendable {
        /// An AlarmKit alarm.
        case alarm
        /// A Time Sensitive notification.
        case notification
    }

    public var babyID: String
    public var purpose: Purpose
    public var mechanism: Mechanism
    public var fireDate: Date
    /// The feed start the alert is measured from, for the alert's text.
    public var lastFeedStart: Date

    /// The same for every run with the same baby, purpose and mechanism, so applying the output
    /// again replaces rather than adds.
    public var key: String { "\(babyID).\(purpose.rawValue).\(mechanism.rawValue)" }
}

/// How long after the window closes the follow-up alert goes off.
public let followUpDelay: TimeInterval = 10 * 60

/// Works out every alert this phone should have scheduled, from the newest data it holds.
///
/// A pure function: the same inputs always give the same output. It reads only the unencrypted
/// top-level fields of each event (`startedAt`, `kind`, `deletedAt`, `babyID`, and the server's
/// creation time), never the payload.
///
/// The household time zone comes from `settings`, so it needs no calendar from the phone.
///
/// - Parameters:
///   - events: every event this phone holds, deleted ones included.
///   - settings: the shared household settings.
///   - roster: the rota and the night claims.
///   - pendingChanges: changes waiting for the other phone to confirm them.
///   - corrections: babies whose last feed this phone moved earlier or deleted, in a change iCloud
///     doesn't have yet (`HouseholdData.feedCorrections`): for them it alerts as if on duty.
///   - me: the parent and phone this runs on.
///   - now: the current time. Alerts at or before it are left out.
/// - Returns: the alerts, sorted by fire date.
public func reconcile(
    events: [Event],
    settings: HouseholdSettings,
    roster: DutyRoster,
    pendingChanges: [PendingChange],
    corrections: [String: FeedCorrection] = [:],
    me: Me,
    now: Date
) -> [DesiredAlert] {
    let alerts = everyAlert(events: events, settings: settings, roster: roster, pendingChanges: pendingChanges,
                            corrections: corrections, me: me, now: now)
    let future = alerts.filter { $0.fireDate > now }
    return separatingAlarmMinutes(future).sorted { ($0.fireDate, $0.key) < ($1.fireDate, $1.key) }
}

/// Every alert the rules give for the latest feeds at `now`, past and future: `reconcile` keeps
/// the future ones, `passedAlerts` the others.
func everyAlert(
    events: [Event],
    settings: HouseholdSettings,
    roster: DutyRoster,
    pendingChanges: [PendingChange],
    corrections: [String: FeedCorrection] = [:],
    me: Me,
    now: Date
) -> [DesiredAlert] {
    // The acknowledgement rule: while a change this phone made is unconfirmed, this phone alerts
    // as if on duty, using the stricter of the old and new settings.
    let myPending = pendingChanges.filter { $0.madeBy == me.id && $0.acknowledgedAt == nil }
    var effective = settings
    for change in myPending {
        if let previous = change.previousSettings { effective = effective.stricter(with: previous) }
    }
    let rules = AlertRules(settings: effective, roster: roster, me: me, forcedOnDuty: !myPending.isEmpty)
    let asIfOnDuty = AlertRules(settings: effective, roster: roster, me: me, forcedOnDuty: true)

    guard effective.window.alertsEnabled else { return [] }

    let babies = Set(events.lazy.filter(\.isLiveFeed).map(\.babyID)).sorted()
    var alerts: [DesiredAlert] = []
    for baby in babies {
        guard let lastStart = events.latestFeedStart(babyID: baby, now: now) else { continue }
        let window = FeedWindow(lastFeedStart: lastStart, settings: effective.window)

        func add(_ purpose: DesiredAlert.Purpose, _ mechanism: DesiredAlert.Mechanism, at date: Date) {
            alerts.append(DesiredAlert(babyID: baby, purpose: purpose, mechanism: mechanism, fireDate: date, lastFeedStart: lastStart))
        }
        func addInStyle(_ style: AlertStyle, _ purpose: DesiredAlert.Purpose, at date: Date) {
            add(purpose, .notification, at: date)
            if style == .loudAlarm { add(purpose, .alarm, at: date) }
        }

        let correction = corrections[baby]
        let followUpAt = window.closesAt.addingTimeInterval(followUpDelay)
        let backupAt = window.closesAt.addingTimeInterval(effective.window.backupAfterClose)
        /// Adds an alert in this phone's own style at `date`, or, where it would stay silent while
        /// its correction waits to be sent, as if on duty. One the correction moved up to the
        /// minute of a stronger alert, `next`, is left to that one: two alarms never share a minute,
        /// and the backup must not be the one that waits (`separatingAlarmMinutes`).
        func addForDuty(_ purpose: DesiredAlert.Purpose, at date: Date, next: Date) {
            if let style = rules.style(at: date) {
                addInStyle(style, purpose, at: date)
            } else if let correction {
                let due = correction.due(date, window: effective.window, now: now)
                guard due == date || alarmMinute(due) < alarmMinute(next), let style = asIfOnDuty.style(at: due) else { return }
                addInStyle(style, purpose, at: due)
            }
        }

        if me.preferences.windowOpensNudge, window.opensAt < window.closesAt,
           (correction == nil ? rules : asIfOnDuty).style(at: window.opensAt) != nil {
            add(.windowOpens, .notification, at: window.opensAt)
        }
        addForDuty(.windowCloses, at: window.closesAt, next: followUpAt)
        addForDuty(.followUp, at: followUpAt, next: backupAt)
        // The backup rings on both phones, day or night, whatever each parent chose.
        addInStyle(.loudAlarm, .backup, at: backupAt)
    }

    return alerts
}

/// `reconcile`'s alerts whose time has passed by `now`: the same rules, left out of `reconcile`.
/// A change (a feed's start moved earlier, a feed deleted, a shorter window) can move an alert that
/// had not gone off yet to a time already past; `catchUpAlerts` then sets it off at once instead
/// of dropping it (the users' choice A, 21 Nov 2026: when unsure, alert too much).
public func passedAlerts(

    events: [Event],
    settings: HouseholdSettings,
    roster: DutyRoster,
    pendingChanges: [PendingChange],
    corrections: [String: FeedCorrection] = [:],
    me: Me,
    now: Date

) -> [DesiredAlert] {
    everyAlert(events: events, settings: settings, roster: roster, pendingChanges: pendingChanges,
               corrections: corrections, me: me, now: now)
        .filter { $0.fireDate <= now }
}

/// Decides whether, and how, this phone alerts at a given moment, for the alerts that depend on
/// duty. Day or night is decided by when the alert fires, not by when it is scheduled.
struct AlertRules {
    let settings: HouseholdSettings
    let roster: DutyRoster
    let me: Me
    let forcedOnDuty: Bool

    /// This parent's style at `date`, or nil when this phone stays silent then.
    func style(at date: Date) -> AlertStyle? {
        let prefs = me.preferences
        switch settings.dayHours.period(at: date, in: settings.timeZone) {
        case .night(let night):
            return forcedOnDuty || roster.onDuty(night: night) == me.id ? prefs.nightStyle : nil
        case .day(let day):
            if !forcedOnDuty, isInLieIn(date, on: day),
               roster.onDuty(night: settings.dayHours.nightEnding(on: day)) != me.id {
                return nil
            }
            return prefs.dayStyle
        }
    }

    /// True when `date` is in the morning before this parent's lie-in time and they haven't
    /// opened the app since the day started.
    private func isInLieIn(_ date: Date, on day: PlainDate) -> Bool {
        guard let lieIn = me.preferences.lieInUntil else { return false }
        let dayStart = settings.dayHours.dayStart
        let time = WallClock.reading(date, in: settings.timeZone).time
        guard time >= dayStart, time < lieIn else { return false }
        if let opened = me.lastForegroundAt, opened <= date {
            let reading = WallClock.reading(opened, in: settings.timeZone)
            if reading.date == day, reading.time >= dayStart { return false }
        }
        return true
    }
}

/// Moves alarms so no two on this phone go off in the same minute. Two AlarmKit alarms in the
/// same minute have been reported to both stay silent. An alarm only ever moves later, to the
/// start of the next free minute.
func separatingAlarmMinutes(_ alerts: [DesiredAlert]) -> [DesiredAlert] {
    var result = alerts.filter { $0.mechanism != .alarm }
    let alarms = alerts.filter { $0.mechanism == .alarm }.sorted { ($0.fireDate, $0.key) < ($1.fireDate, $1.key) }
    var lastMinute: Int?
    for var alarm in alarms {
        var minute = Int((alarm.fireDate.timeIntervalSince1970 / 60).rounded(.down))
        if let last = lastMinute, minute <= last {
            minute = last + 1
            alarm.fireDate = Date(timeIntervalSince1970: TimeInterval(minute * 60))
        }
        lastMinute = minute
        result.append(alarm)
    }
    return result
}
