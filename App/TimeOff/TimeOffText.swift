import FeedingCore
import Foundation

/// The Time off tab's words (`docs/planning/26-time-off.md`). Facts only, the same for both parents:
/// never who has had more, never "fair" or "owed" (R1 of `DESIGN.md`).
enum TimeOffText {
    static let title = "Time off"
    static let book = "Book time off"
    static let log = "Log time off"
    static let nothingYet = "No time off yet. Only time that has happened counts here."
    static let nothingThatDay = "No time off."
    static let alarms = "The feed alarms don't change when a parent is off."

    static func part(_ part: TimeOffPart) -> String {
        switch part {
        case .fullDay: "Full day"
        case .morning: "Morning"
        case .afternoon: "Afternoon"
        default: "Hours"
        }
    }

    /// "07:00 to 14:00" under a part's name in the form; for Hours, what it is for.
    static func partTimes(_ part: TimeOffPart) -> String {
        guard let times = part.times else { return "You choose" }
        return "\(times.start) to \(times.end)"
    }

    /// "Full day", "19:30 to 22:00": a part by its name, hours by their times.
    static func when(_ off: TimeOff, in zone: TimeZone) -> String {
        off.part.times == nil ? "\(clock(off.start, in: zone)) to \(clock(off.end, in: zone))" : part(off.part)
    }

    /// "Full day · Climbing".
    static func line(_ off: TimeOff, in zone: TimeZone) -> String {
        [when(off, in: zone), off.what].compactMap { $0 }.joined(separator: " · ")
    }

    static func clock(_ moment: Date, in zone: TimeZone) -> String { TimeOfDay(moment, in: zone).description }

    /// "14h", "4h 30m", "45m".
    static func amount(_ seconds: TimeInterval) -> String {
        let minutes = Int((max(0, seconds) / 60).rounded())
        let (hours, rest) = (minutes / 60, minutes % 60)
        if hours == 0 { return "\(rest)m" }
        return rest == 0 ? "\(hours)h" : "\(hours)h \(rest)m"
    }

    static func spokenAmount(_ seconds: TimeInterval) -> String {
        let minutes = Int((max(0, seconds) / 60).rounded())
        let (hours, rest) = (minutes / 60, minutes % 60)
        let hourWords = hours == 1 ? "1 hour" : "\(hours) hours"
        let minuteWords = rest == 1 ? "1 minute" : "\(rest) minutes"
        if hours == 0 { return minuteWords }
        return rest == 0 ? hourWords : "\(hourWords) \(minuteWords)"
    }

    // MARK: Days

    /// "Sunday 27 December", with the year when it isn't this one. Never "tomorrow": a notice can
    /// be read a day late.
    static func date(_ day: PlainDate, today: PlainDate, in zone: TimeZone, locale: Locale = .current) -> String {
        var style = Date.FormatStyle(timeZone: zone).weekday(.wide).day().month(.wide)
        if day.year != today.year { style = style.year() }
        style.locale = locale
        return GraphText.midday(day, in: zone).formatted(style)
    }

    /// The same with "Today", "Yesterday" and "Tomorrow", on the screen.
    static func day(_ day: PlainDate, today: PlainDate, in zone: TimeZone, locale: Locale = .current) -> String {
        switch day.days(since: today) {
        case 0: "Today"
        case 1: "Tomorrow"
        case -1: "Yesterday"
        default: date(day, today: today, in: zone, locale: locale)
        }
    }

    /// "December", or "January 2027" in another year.
    static func month(_ month: PlainDate, today: PlainDate, in zone: TimeZone, locale: Locale = .current) -> String {
        var style = Date.FormatStyle(timeZone: zone).month(.wide)
        if month.year != today.year { style = style.year() }
        style.locale = locale
        return GraphText.midday(month, in: zone).formatted(style)
    }

    /// "Sunday 27 December, full day": an entry in a sentence.
    static func dayAndTime(_ off: TimeOff, today: PlainDate, in zone: TimeZone, locale: Locale = .current) -> String {
        "\(date(PlainDate(off.start, in: zone), today: today, in: zone, locale: locale)), \(when(off, in: zone).lowercasedFirst)"
    }

    // MARK: The bar

    static func rangeTitle(_ range: TimeOffRange) -> String {
        switch range {
        case .month: "This month"
        case .threeMonths: "3 months"
        case .all: "All"
        }
    }

    static func booked(_ seconds: TimeInterval) -> String { "+ \(amount(seconds)) booked" }
    static func difference(_ seconds: TimeInterval) -> String { "Difference \(amount(seconds))" }

    static func spokenBalance(_ range: TimeOffRange, _ parents: [(name: String, taken: TimeInterval, booked: TimeInterval)]) -> String {
        let each = parents.map { "\($0.name), \(spokenAmount($0.taken))" + ($0.booked > 0 ? ", and \(spokenAmount($0.booked)) booked" : "") }
        var words = ["Time off so far. \(rangeTitle(range))"] + each
        if parents.count == 2 { words.append("Difference \(spokenAmount(abs(parents[0].taken - parents[1].taken)))") }
        return words.joined(separator: ". ") + "."
    }

    // MARK: Where an entry stands

    /// Under an entry in the day's list; nil for time that has happened.
    static func status(_ entry: TimeOffEntry, other: String, now: Date) -> String? {
        switch entry.status {
        case .waiting: entry.passedUnanswered(at: now) ? "Not answered in time" : "Waiting for \(other)"
        case .declined: "\(other) said not then"
        case .agreed: entry.timeOff.start > now ? "Booked" : entry.timeOff.end > now ? "Now" : nil
        }
    }

    /// A day of the calendar for VoiceOver.
    static func spokenDay(_ day: TimeOffDay, today: PlainDate, name: (MemberID) -> String, other: (MemberID) -> String,
                          now: Date, in zone: TimeZone, locale: Locale = .current) -> String {
        let title = date(day.date, today: today, in: zone, locale: locale) + (day.date == today ? ", today" : "")
        guard !day.entries.isEmpty else { return "\(title). \(nothingThatDay)" }
        let entries = day.entries.map { entry in
            ["\(name(entry.member)) off", when(entry.timeOff, in: zone).lowercasedFirst,
             status(entry, other: other(entry.member), now: now)].compactMap { $0 }.joined(separator: ", ")
        }
        return ([title] + entries).joined(separator: ". ") + "."
    }

    // MARK: Asking

    static func asks(_ name: String) -> String { "\(name) asked for time off" }
    static let yes = "Yes"
    static let notThen = "Not then"
    static func saidNotThen(_ name: String) -> String { "\(name) said not then" }
    static let didItHappen = "Did this happen?"
    static let itHappened = "It happened"
    static let itDidnt = "It didn't"

    // MARK: The form

    /// What Save will do.
    static func outcome(asks: Bool, past: Bool, mine: Bool, other: String) -> String {
        if past { return "This is over, so it counts as soon as you save it." }
        if asks { return "\(other) is asked first. It is booked when they say yes." }
        return mine ? "It is booked as soon as you save it." : "You give \(other) this time off. They are told."
    }

    /// Time off that is already there at that time.
    static func alreadyOff(_ name: String, _ off: TimeOff, in zone: TimeZone) -> String {
        "\(name) already has time off then (\(when(off, in: zone).lowercasedFirst)). The same time counts once."
    }

    static func bothOff(_ name: String, _ off: TimeOff, in zone: TimeZone) -> String {
        "\(name) has time off then too (\(when(off, in: zone).lowercasedFirst))."
    }

    /// On an ask's card, when this parent is off then as well.
    static func youToo(_ off: TimeOff, in zone: TimeZone) -> String {
        "You have time off then too (\(when(off, in: zone).lowercasedFirst))."
    }

    static let sameTimes = "The two times are the same."
    static let clocksChange = "The clocks change at that time. Choose other times."
    static let removedElsewhere = "This was removed on the other phone."
    static func askAgain(_ name: String) -> String { "\(name) said not then. To ask again, change the day or the time." }
    static func length(_ seconds: TimeInterval, endsNextDay: Bool) -> String {
        amount(seconds) + (endsNextDay ? ", to the next day" : "")
    }

    // MARK: The Undo card

    static func saved(_ off: TimeOff, other: String, now: Date) -> String {
        off.asks ? "Asked \(other)" : off.end <= now ? logged : "Time off booked"
    }

    static let logged = "Time off logged"
    static let removed = "Time off removed"
    static func answered(yes: Bool) -> String { yes ? "You said yes" : "You said not then" }

    // MARK: Notices

    static func notice(_ news: TimeOffNews, name: String, today: PlainDate, in zone: TimeZone, locale: Locale = .current) -> (title: String, body: String) {
        let when = dayAndTime(news.timeOff, today: today, in: zone, locale: locale)
        let body = switch news {
        case .asked: "\(name) asked for time off: \(when). Can you cover?"
        case .agreed: "\(name) said yes: \(when)."
        case .declined: "\(name) said not then: \(when)."
        case .given: "\(name) booked you time off: \(when)."
        case .removed(let off): off.member == off.removedBy ? "\(name) took back their time off: \(when)." : "\(name) removed your time off: \(when)."
        }
        return (title, body)
    }
}

private extension String {
    /// "Full day" in the middle of a sentence: "full day".
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
