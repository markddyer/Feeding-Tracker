import FeedingCore
import Foundation
import Testing
import UserNotifications
@testable import FeedingDev

/// Time off's words, its notices and the tap on one (`docs/planning/26-time-off.md`). The rules
/// themselves are tested in FeedingCore (`TimeOffTests`).
@Suite("Time off words and notices")
@MainActor
struct TimeOffTextTests {
    let me: MemberID = "parent-a"
    let other: MemberID = "parent-b"
    let london = TimeZone(identifier: "Europe/London")!
    let british = Locale(identifier: "en_GB")
    let today = PlainDate("2026-12-23")!
    let sunday = PlainDate("2026-12-27")!
    let hour: TimeInterval = 3_600

    /// The day before the time off, unless a test says otherwise.
    var now: Date { today.moment(at: TimeOfDay(hour: 9)!, in: london) }

    func household() -> HouseholdData {
        var data = HouseholdData()
        for member in [me, other] {
            data.put(PlainRecord(type: .member, name: member.rawValue, modifiedAt: now - 86_400, payload: nil))
        }
        return data
    }

    func draft(_ part: TimeOffPart, for member: MemberID, on day: PlainDate? = nil, what: String? = nil) -> TimeOffDraft {
        let span = part.span(on: day ?? sunday, in: london)!
        return TimeOffDraft(member: member, part: part, start: span.start, end: span.end, what: what)
    }

    func hours(_ from: Int, _ to: Int, for member: MemberID) -> TimeOffDraft {
        TimeOffDraft(member: member, part: .hours, start: sunday.moment(at: TimeOfDay(hour: from)!, in: london),
                     end: sunday.moment(at: TimeOfDay(hour: to, minute: 30)!, in: london))
    }

    /// The macros can't call a changing function themselves.
    func must(_ off: TimeOff?) throws -> TimeOff { try #require(off) }

    // MARK: Words

    @Test(arguments: [(0.0, "0m", "0 minutes"), (0.75, "45m", "45 minutes"), (1, "1h", "1 hour"),
                      (4.5, "4h 30m", "4 hours 30 minutes"), (14, "14h", "14 hours")])
    func amountsAreShortOnScreenAndWholeForVoiceOver(_ hours: Double, _ shown: String, _ spoken: String) {
        #expect(TimeOffText.amount(hours * hour) == shown)
        #expect(TimeOffText.spokenAmount(hours * hour) == spoken)
    }

    @Test func anEntryIsNamedByItsPartOrItsTimes() throws {
        var data = household()
        let full = data.addTimeOff(draft(.fullDay, for: me, what: "Climbing"), by: me, now: now)
        let evening = data.addTimeOff(hours(19, 21, for: me), by: me, now: now)
        #expect(TimeOffText.line(try #require(full), in: london) == "Full day · Climbing")
        #expect(TimeOffText.line(try #require(evening), in: london) == "19:00 to 21:30")
        #expect(TimeOffText.dayAndTime(try #require(full), today: today, in: london, locale: british) == "Sunday 27 December, full day")
        #expect(TimeOffText.partTimes(.morning) == "07:00 to 14:00" && TimeOffText.partTimes(.hours) == "You choose")
    }

    @Test func daysAreNamedNearTodayAndTheYearShowsOnlyWhenItIsAnother() {
        #expect(TimeOffText.day(today, today: today, in: london) == "Today")
        #expect(TimeOffText.day(today.adding(days: 1), today: today, in: london) == "Tomorrow")
        #expect(TimeOffText.day(today.adding(days: -1), today: today, in: london) == "Yesterday")
        #expect(TimeOffText.month(PlainDate("2026-12-01")!, today: today, in: london, locale: british) == "December")
        #expect(TimeOffText.month(PlainDate("2027-01-01")!, today: today, in: london, locale: british) == "January 2027")
    }

    @Test func theBarIsReadInOneSentenceWithNoVerdict() {
        let words = TimeOffText.spokenBalance(.month, [("Sam", 23 * hour, 7 * hour), ("Alex", 20 * hour, 0)])
        #expect(words == "Time off so far. This month. Sam, 23 hours, and 7 hours booked. Alex, 20 hours. Difference 3 hours.")
    }

    @Test func aDayIsReadWithNamesKeptWhole() throws {
        var data = household()
        let off = try must(data.addTimeOff(draft(.morning, for: me), by: me, now: now))
        func spoken() -> String {
            TimeOffText.spokenDay(timeOffDay(sunday, data.timeOffEntries, now: now, timeZone: london, minimum: 0), today: today,
                                  name: { $0 == me ? "Alex" : "Sam" }, other: { $0 == me ? "Sam" : "Alex" }, now: now, in: london, locale: british)
        }
        #expect(spoken() == "Sunday 27 December. Alex off, morning, Waiting for Sam.")
        let answered = data.answerTimeOff(off, yes: false, by: other, now: now)
        #expect(answered)
        // A "Not then" leaves the calendar: only its card at the top speaks of it.
        #expect(spoken() == "Sunday 27 December. No time off.")
        #expect(TimeOffText.status(data.timeOffEntries[0], other: "Sam", now: now) == "Sam said not then")
    }

    @Test func theFormSaysWhatSaveWillDo() {
        #expect(TimeOffText.outcome(asks: true, past: false, mine: true, other: "Sam") == "Sam is asked first. It is booked when they say yes.")
        #expect(TimeOffText.outcome(asks: false, past: true, mine: true, other: "Sam") == "This is over, so it counts as soon as you save it.")
        #expect(TimeOffText.outcome(asks: false, past: false, mine: false, other: "Sam") == "You give Sam this time off. They are told.")
    }

    // MARK: The form's first hours

    @Test func loggingTodayOffersTheTwoHoursJustGone() {
        let half = today.moment(at: TimeOfDay(hour: 15, minute: 40)!, in: london)
        let hours = TimeOffEditor.Fields.hours(on: today, now: half, in: london)
        #expect(hours.from == TimeOfDay(hour: 13, minute: 30)! && hours.to == TimeOfDay(hour: 15, minute: 30)!)
        let evening = TimeOffEditor.Fields.hours(on: sunday, now: half, in: london)
        #expect(evening.from == TimeOfDay(hour: 19)! && evening.to == TimeOfDay(hour: 22)!)
        // Just after midnight there is no "two hours ago" on the same day.
        let night = TimeOffEditor.Fields.hours(on: today, now: today.moment(at: TimeOfDay(hour: 0, minute: 30)!, in: london), in: london)
        #expect(night.from == TimeOfDay(hour: 19)!)
    }

    @Test func hoursPastMidnightEndTheNextDay() {
        let fields = TimeOffEditor.Fields(member: me, day: sunday, part: .hours, from: TimeOfDay(hour: 20)!, to: TimeOfDay(hour: 1)!)
        let span = fields.span(in: london)
        // The hour the clocks skip in spring puts the start after the end: the form refuses it.
        let skipped = TimeOffEditor.Fields(member: me, day: PlainDate("2027-03-28")!, part: .hours, from: TimeOfDay(hour: 1, minute: 30)!,
                                           to: TimeOfDay(hour: 2, minute: 15)!).span(in: london)
        #expect(skipped.end <= skipped.start)
        #expect(fields.endsNextDay && span.end.timeIntervalSince(span.start) == 5 * hour)
    }

    // MARK: Notices

    @Test func eachNoticeSaysWhoAndWhen() throws {
        var data = household()
        let ask = try must(data.addTimeOff(draft(.fullDay, for: other), by: other, now: now))
        let news = try #require(data.timeOffNews(me: me, now: now).first)
        let words = TimeOffText.notice(news, name: "Sam", today: today, in: london, locale: british)
        #expect(words.title == "Time off")
        #expect(words.body == "Sam asked for time off: Sunday 27 December, full day. Can you cover?")
        let agreed = TimeOffText.notice(.agreed(ask), name: "Alex", today: today, in: london, locale: british)
        #expect(agreed.body == "Alex said yes: Sunday 27 December, full day.")
    }

    @Test func eachIsToldOnce() throws {
        var data = household()
        data.addTimeOff(draft(.fullDay, for: other), by: other, now: now)
        let news = data.timeOffNews(me: me, now: now)
        #expect(TimeOffNotifier.toTell(news, told: [], me: me) == news)
        #expect(TimeOffNotifier.toTell(news, told: news.map(\.id), me: me).isEmpty)
    }

    /// Given and taken back before this phone heard of it: nothing to tell.
    @Test func timeOffTakenBackBeforeItWasHeardIsNotTold() throws {
        var data = household()
        let given = try must(data.addTimeOff(draft(.fullDay, for: me), by: other, now: now))
        let told = data.timeOffNews(me: me, now: now).map(\.id)
        data.removeTimeOff(given.id, by: other, now: now + 60)
        let removed = data.timeOffNews(me: me, now: now + 60)
        #expect(!removed.isEmpty)
        #expect(TimeOffNotifier.toTell(removed, told: [], me: me).isEmpty)
        #expect(TimeOffNotifier.toTell(removed, told: told, me: me) == removed)
    }

    /// Told of Saturday; then it moved to Sunday and was removed while this phone was away.
    @Test func timeOffThatMovedAndThenWentIsTold() throws {
        var data = household()
        let given = try must(data.addTimeOff(draft(.fullDay, for: me, on: sunday.adding(days: -1)), by: other, now: now))
        let told = data.timeOffNews(me: me, now: now).map(\.id)
        data.changeTimeOff(given.id, to: draft(.fullDay, for: me), opened: given.draft, by: other, now: now + 60)
        data.removeTimeOff(given.id, by: other, now: now + 120)
        let removed = data.timeOffNews(me: me, now: now + 120)
        #expect(!removed.isEmpty)
        #expect(TimeOffNotifier.toTell(removed, told: told, me: me) == removed)
    }

    /// With the app open it is as quiet as a new first's notice; a feed alert is unchanged.
    @Test func aNoticeAboutTimeOffIsQuietWithTheAppOpen() throws {
        var data = household()
        data.addTimeOff(draft(.fullDay, for: other), by: other, now: now)
        let id = try #require(data.timeOffNews(me: me, now: now).first).id
        #expect(NotificationDelegate.presentation(for: id, isNight: true) == [.list])
        #expect(NotificationDelegate.presentation(for: id, isNight: false) == [.banner, .list])
        #expect(NotificationDelegate.presentation(for: "feed-window", isNight: true) == [.banner, .list, .sound])
    }

    @Test func aTappedNoticeIsShownOnce() {
        let taps = NotificationTaps()
        taps.showTimeOff("entry")
        #expect(taps.timeOffRequests == 1)
        #expect(taps.takePendingTimeOff() == "entry")
        #expect(taps.takePendingTimeOff() == nil)
    }
}
