import Foundation
import Testing
@testable import FeedingCore

/// Time off (`docs/planning/26-time-off.md`): asking first (TO3 B), what counts, and the calendar.
@Suite("Time off")
struct TimeOffTests {
    /// Wednesday 23 December 2026, 09:00.
    let now = at(2026, 12, 23, 9)
    let sunday = date("2026-12-27")

    func household(both: Bool = true) -> HouseholdData {
        var data = HouseholdData()
        for member in both ? [parentA, parentB] : [parentA] {
            data.put(PlainRecord(type: .member, name: member.rawValue, modifiedAt: at(2026, 11, 1, 9), payload: nil))
        }
        return data
    }

    func draft(_ part: TimeOffPart, on day: PlainDate, for member: MemberID = parentA, what: String? = nil, in zone: TimeZone = london) -> TimeOffDraft {
        let span = part.span(on: day, in: zone)!
        return TimeOffDraft(member: member, part: part, start: span.start, end: span.end, what: what)
    }

    func hours(_ start: Date, _ end: Date, for member: MemberID = parentA) -> TimeOffDraft {
        TimeOffDraft(member: member, part: .hours, start: start, end: end)
    }

    /// Saves the form over the entry as it is now, as when nothing arrived while it was open.
    @discardableResult
    func change(_ data: inout HouseholdData, _ id: String, to draft: TimeOffDraft, by member: MemberID, now: Date) -> TimeOff? {
        data.timeOff(id).flatMap { data.changeTimeOff(id, to: draft, opened: $0.draft, by: member, now: now) }
    }

    /// Sends what one phone wrote to the other: the later save of each record wins, as in iCloud.
    func sync(_ from: HouseholdData, to other: inout HouseholdData) {
        for record in from.plainRecords(of: .setting) {
            if let theirs = other.plainRecord(.setting, record.name), theirs.modifiedAt >= record.modifiedAt { continue }
            other.put(record)
        }
    }

    /// The macros can't call a changing function themselves.
    func must(_ off: TimeOff?) throws -> TimeOff { try #require(off) }

    func status(_ data: HouseholdData, _ id: String) throws -> TimeOffStatus {
        data.timeOffStatus(try #require(data.timeOff(id)))
    }

    // MARK: The parts of a day (TO4 B)

    @Test func aFullDayIsFourteenHoursAndTheHalvesMakeOne() {
        let day = draft(.fullDay, on: sunday), morning = draft(.morning, on: sunday), afternoon = draft(.afternoon, on: sunday)
        #expect(day.start == at(2026, 12, 27, 7) && day.end == at(2026, 12, 27, 21))
        #expect(day.end.timeIntervalSince(day.start) == .hours(14))
        #expect(morning.start == day.start && morning.end == afternoon.start && afternoon.end == day.end)
        #expect(TimeOffPart.hours.times == nil)
        #expect(TimeOffPart(rawValue: "fortnight").times == nil)
    }

    @Test(arguments: ["2026-03-29", "2026-10-25"]) func aFullDayKeepsItsHoursWhenTheClocksChange(_ day: String) {
        // The clocks change before 07:00, so the day off is still 07:00 to 21:00, 14 hours.
        let off = draft(.fullDay, on: date(day))
        #expect(off.end.timeIntervalSince(off.start) == .hours(14))
        #expect(WallClock.reading(off.start, in: london).time == time("07:00"))
        #expect(WallClock.reading(off.end, in: london).time == time("21:00"))
    }

    @Test func aHalfHourTimeZoneKeepsTheClock() {
        let kolkata = TimeZone(identifier: "Asia/Kolkata")!
        let off = draft(.morning, on: sunday, in: kolkata)
        #expect(off.start == at(2026, 12, 27, 1, 30, in: utc))
        #expect(off.end.timeIntervalSince(off.start) == .hours(7))
    }

    // MARK: Asking first (TO3 B)

    @Test func bookingMyOwnTimeOffAsksTheOtherParent() throws {
        var data = household()
        let off = try must(data.addTimeOff(draft(.fullDay, on: sunday, what: "  Climbing "), id: "x", by: parentA, now: now))
        #expect(off.asks && off.what == "Climbing")
        #expect(try status(data, "x") == .waiting)
        #expect(data.timeOffNews(me: parentB, now: now) == [.asked(off)])
        #expect(data.timeOffNews(me: parentA, now: now).isEmpty)
        #expect(timeOffBalance(data.timeOffEntries, range: .month, now: now, timeZone: london).booked[parentA] == nil)
    }

    @Test func yesBooksItAndTheAskerHears() throws {
        var data = household()
        let off = try must(data.addTimeOff(draft(.fullDay, on: sunday), id: "x", by: parentA, now: now))
        let answered1 = data.answerTimeOff(off, yes: true, by: parentB, now: now + 60)
        #expect(answered1)
        #expect(try status(data, "x") == .agreed)
        #expect(data.timeOffNews(me: parentA, now: now + 60) == [.agreed(off)])
        #expect(data.timeOffNews(me: parentB, now: now + 60).isEmpty)
        #expect(timeOffBalance(data.timeOffEntries, range: .month, now: now, timeZone: london).booked[parentA] == .hours(14))
    }

    @Test func notThenIsToldAndIsNotOnTheCalendar() throws {
        var data = household()
        let off = try must(data.addTimeOff(draft(.fullDay, on: sunday), id: "x", by: parentA, now: now))
        let answered2 = data.answerTimeOff(off, yes: false, by: parentB, now: now + 60)
        #expect(answered2)
        #expect(try status(data, "x") == .declined)
        #expect(data.timeOffNews(me: parentA, now: now + 60) == [.declined(off)])
        #expect(timeOffDay(sunday, data.timeOffEntries, now: now, timeZone: london, minimum: 0.3).entries.isEmpty)
    }

    @Test func nobodyAnswersTheirOwnAsk() throws {
        var data = household()
        let off = try must(data.addTimeOff(draft(.fullDay, on: sunday), id: "x", by: parentA, now: now))
        let answered3 = data.answerTimeOff(off, yes: true, by: parentA, now: now)
        #expect(!answered3)
        #expect(try status(data, "x") == .waiting)
        // Not even a record that says so, from a broken build.
        data.putSetting(TimeOffReply(id: "x", setAt: off.setAt, by: parentA, yes: true, repliedAt: now),
                        key: SettingKey.timeOffReply(to: off), now: now)
        #expect(try status(data, "x") == .waiting)
    }

    @Test func aNewTimeAsksAgainAndTheOldYesDoesNotCount() throws {
        var data = household()
        let off = try must(data.addTimeOff(draft(.morning, on: sunday), id: "x", by: parentA, now: now))
        data.answerTimeOff(off, yes: true, by: parentB, now: now + 60)
        let moved = try must(change(&data, "x", to: draft(.fullDay, on: sunday), by: parentA, now: now + 120))
        #expect(try status(data, "x") == .waiting)
        #expect(data.timeOffNews(me: parentB, now: now + 120) == [.asked(moved)])
        // A tap on the first ask, still on the other phone's screen, answers nothing.
        let answered4 = data.answerTimeOff(off, yes: true, by: parentB, now: now + 130)
        #expect(!answered4)
        #expect(try status(data, "x") == .waiting)
    }

    @Test func aYesThatArrivesAfterTheTimeChangedDoesNotCount() throws {
        // Parent B says yes with no signal, while Parent A moves it: each writes their own record.
        var data = household()
        let off = try must(data.addTimeOff(draft(.morning, on: sunday), id: "x", by: parentA, now: now))
        var other = data
        other.answerTimeOff(off, yes: true, by: parentB, now: now + 300)
        change(&data, "x", to: draft(.afternoon, on: sunday), by: parentA, now: now + 60)
        sync(other, to: &data)
        #expect(try status(data, "x") == .waiting)
        // Nor does it get in the way of the answer to the new time, however late its clock.
        let moved = try #require(data.timeOff("x"))
        let answered = data.answerTimeOff(moved, yes: true, by: parentB, now: now + 90)
        #expect(answered)
        sync(other, to: &data)
        #expect(try status(data, "x") == .agreed)
    }

    @Test func aYesAfterTheTimeIsOverIsNotAnAnswer() throws {
        var data = household()
        let off = try must(data.addTimeOff(draft(.fullDay, on: sunday), id: "x", by: parentA, now: now))
        let late = data.answerTimeOff(off, yes: true, by: parentB, now: off.end)
        #expect(!late)
        #expect(data.timeOffEntries.map { $0.passedUnanswered(at: off.end) } == [true])
    }

    @Test func anAnswerThatArrivesLateIsStillTold() throws {
        var data = household()
        let off = try must(data.addTimeOff(draft(.fullDay, on: sunday), id: "x", by: parentA, now: now))
        data.answerTimeOff(off, yes: false, by: parentB, now: now + 60)
        #expect(data.timeOffNews(me: parentA, now: off.end + 3_600) == [.declined(off)])
        #expect(data.timeOffNews(me: parentA, now: off.end + .hours(25)).isEmpty)
        // Its card is there for as long as it is told.
        #expect(HouseholdData.timeOffTurnedDown(data.timeOffEntries, me: parentA, now: off.end + 3_600).map(\.id) == ["x"])
        #expect(HouseholdData.timeOffTurnedDown(data.timeOffEntries, me: parentA, now: off.end + .hours(25)).isEmpty)
        #expect(HouseholdData.timeOffTurnedDown(data.timeOffEntries, me: parentB, now: now + 60).isEmpty)
    }

    // MARK: Both phones at once

    @Test func newWordsOnTheOtherPhoneNeverBringBackARemovedEntry() throws {
        var mine = household()
        let off = try must(mine.addTimeOff(draft(.morning, on: sunday), id: "x", by: parentB, now: now))
        var theirs = mine
        mine.removeTimeOff("x", by: parentA, now: now + 60)
        change(&theirs, "x", to: draft(.morning, on: sunday, what: "Run"), by: parentB, now: now + 120)
        sync(theirs, to: &mine)
        sync(mine, to: &theirs)
        #expect(mine.timeOffEntries.isEmpty && theirs.timeOffEntries.isEmpty)
        // Undo brings it back with the new words.
        mine.putBackTimeOff("x", now: now + 180)
        #expect(mine.timeOffEntries.map(\.timeOff.what) == ["Run"])
        #expect(mine.timeOff("x")?.start == off.start)
    }

    /// "It didn't", or a removal, on one phone while the other had moved it: the new time stands, as
    /// an ask that can still be answered.
    @Test func aRemovalLeavesATimeSetMeanwhile() throws {
        var mine = household()
        mine.addTimeOff(draft(.fullDay, on: sunday), id: "x", by: parentA, now: now)
        var theirs = mine
        let after = at(2026, 12, 28, 9)
        theirs.removeTimeOff("x", by: parentB, now: after + 60)
        change(&mine, "x", to: draft(.fullDay, on: date("2027-01-03")), by: parentA, now: after)
        sync(theirs, to: &mine)
        sync(mine, to: &theirs)
        #expect(mine.timeOffEntries.map(\.status) == [.waiting])
        #expect(HouseholdData.timeOffToAnswer(theirs.timeOffEntries, me: parentB, now: after).map(\.id) == ["x"])
    }

    @Test func aFormOpenDuringAMoveSavesOnlyWhatWasTyped() throws {
        var data = household()
        let off = try must(data.addTimeOff(draft(.morning, on: sunday), id: "x", by: parentB, now: now))
        let monday = draft(.afternoon, on: date("2026-12-28"))
        change(&data, "x", to: monday, by: parentB, now: now + 60)
        // The form opened before that arrived; only the words were typed.
        var typed = off.draft
        typed.what = "Run"
        data.changeTimeOff("x", to: typed, opened: off.draft, by: parentA, now: now + 120)
        #expect(data.timeOff("x")?.start == monday.start && data.timeOff("x")?.what == "Run")
        #expect(try status(data, "x") == .agreed)
    }

    @Test func aRemovedEntryCanNotBeChanged() throws {
        var data = household()
        let off = try must(data.addTimeOff(draft(.morning, on: sunday), id: "x", by: parentA, now: now))
        data.removeTimeOff("x", by: parentB, now: now + 60)
        let changed = data.changeTimeOff("x", to: draft(.fullDay, on: sunday), opened: off.draft, by: parentA, now: now + 120)
        #expect(changed == nil && data.timeOffEntries.isEmpty)
    }

    @Test func newWordsKeepTheYes() throws {
        var data = household()
        let off = try must(data.addTimeOff(draft(.morning, on: sunday), id: "x", by: parentA, now: now))
        data.answerTimeOff(off, yes: true, by: parentB, now: now + 60)
        change(&data, "x", to: draft(.morning, on: sunday, what: "Run"), by: parentA, now: now + 120)
        #expect(try status(data, "x") == .agreed)
        #expect(data.timeOff("x")?.what == "Run")
        #expect(data.timeOffNews(me: parentA, now: now + 120).map(\.id) == [TimeOffNews.agreed(off).id])
    }

    @Test func onlyANewTimeAsksAgainAfterANotThen() throws {
        var data = household()
        let off = try must(data.addTimeOff(draft(.morning, on: sunday), id: "x", by: parentA, now: now))
        data.answerTimeOff(off, yes: false, by: parentB, now: now + 60)
        change(&data, "x", to: draft(.morning, on: sunday, what: "Please"), by: parentA, now: now + 120)
        #expect(try status(data, "x") == .declined)
        let again = try must(change(&data, "x", to: draft(.afternoon, on: sunday), by: parentA, now: now + 180))
        #expect(try status(data, "x") == .waiting)
        #expect(TimeOffNews.asked(again).id != TimeOffNews.asked(off).id)
    }

    @Test func theCoveringParentGivesItWithNoAsk() throws {
        var data = household()
        let off = try must(data.addTimeOff(draft(.fullDay, on: sunday), id: "x", by: parentB, now: now))
        #expect(!off.asks)
        #expect(try status(data, "x") == .agreed)
        #expect(data.timeOffNews(me: parentA, now: now) == [.given(off)])
        #expect(data.timeOffNews(me: parentB, now: now).isEmpty)
    }

    @Test func theCoveringParentsChangeStaysAgreed() throws {
        var data = household()
        let off = try must(data.addTimeOff(draft(.morning, on: sunday), id: "x", by: parentA, now: now))
        data.answerTimeOff(off, yes: true, by: parentB, now: now + 60)
        let moved = try must(change(&data, "x", to: draft(.fullDay, on: sunday), by: parentB, now: now + 120))
        #expect(try status(data, "x") == .agreed)
        #expect(data.timeOffNews(me: parentA, now: now + 120) == [.given(moved)])
    }

    @Test func undoOfAnAnswerWaitsAgain() throws {
        var data = household()
        let off = try must(data.addTimeOff(draft(.fullDay, on: sunday), id: "x", by: parentA, now: now))
        data.answerTimeOff(off, yes: false, by: parentB, now: now + 60)
        data.takeBackTimeOffAnswer(to: off, by: parentB, now: now + 65)
        #expect(try status(data, "x") == .waiting)
        let answered5 = data.answerTimeOff(off, yes: true, by: parentB, now: now + 70)
        #expect(answered5)
        #expect(try status(data, "x") == .agreed)
    }

    @Test func withOneParentThereIsNobodyToAsk() throws {
        var data = household(both: false)
        let off = try must(data.addTimeOff(draft(.fullDay, on: sunday), by: parentA, now: now))
        #expect(!off.asks)
    }

    // MARK: Logged afterwards

    @Test func timeGoneByCountsAtOnce() throws {
        var data = household()
        let off = try must(data.addTimeOff(draft(.afternoon, on: date("2026-12-22")), id: "x", by: parentA, now: now))
        #expect(!off.asks)
        #expect(data.timeOffNews(me: parentB, now: now).isEmpty)
        let balance = timeOffBalance(data.timeOffEntries, range: .month, now: now, timeZone: london)
        #expect(balance.taken[parentA] == .hours(7) && balance.booked[parentA] == 0)
    }

    @Test func timeThatPassedWithNoAnswerCountsOnlyOnceAParentSaysSo() throws {
        var data = household()
        data.addTimeOff(draft(.fullDay, on: sunday), id: "x", by: parentA, now: now)
        let after = at(2026, 12, 28, 9)
        #expect(data.timeOffEntries.map { $0.passedUnanswered(at: after) } == [true])
        #expect(data.timeOffNews(me: parentB, now: after).isEmpty)
        #expect(timeOffBalance(data.timeOffEntries, range: .all, now: after, timeZone: london).taken[parentA] == nil)
        let before = try #require(data.timeOff("x"))
        // Not while it is still to come: then the answer is yes or not then.
        data.confirmTimeOff("x", by: parentB, now: now)
        #expect(data.timeOff("x") == before)
        data.confirmTimeOff("x", by: parentB, now: after)
        #expect(timeOffBalance(data.timeOffEntries, range: .all, now: after, timeZone: london).taken[parentA] == .hours(14))
        data.takeBackTimeOffConfirm(before, now: after + 5)
        #expect(try status(data, "x") == .waiting)
    }

    // MARK: Removing

    @Test func aRemovedEntryKeepsItsRecordAndTheOtherParentHears() throws {
        var data = household()
        let off = try must(data.addTimeOff(draft(.fullDay, on: sunday), id: "x", by: parentA, now: now))
        data.answerTimeOff(off, yes: true, by: parentB, now: now + 60)
        data.removeTimeOff("x", by: parentB, now: now + 120)
        let removed = try #require(data.timeOff("x"))
        #expect(data.timeOffEntries.isEmpty && data.plainRecord(.setting, SettingKey.timeOff("x")) != nil)
        #expect(data.timeOffNews(me: parentA, now: now + 120) == [.removed(removed)])
        #expect(data.timeOffNews(me: parentB, now: now + 120).isEmpty)
        data.putBackTimeOff("x", now: now + 125)
        #expect(try status(data, "x") == .agreed)
    }

    @Test func aRemovedAskIsNeverToldAsRemoved() throws {
        var data = household()
        data.addTimeOff(draft(.fullDay, on: sunday), id: "x", by: parentA, now: now)
        data.removeTimeOff("x", by: parentA, now: now + 5)
        #expect(data.timeOffNews(me: parentB, now: now + 5).isEmpty)
    }

    @Test func undoNeverPutsBackOverTheOtherPhonesNewTime() throws {
        var data = household()
        let off = try must(data.addTimeOff(draft(.morning, on: date("2026-12-22")), id: "x", by: parentA, now: now))
        change(&data, "x", to: draft(.fullDay, on: date("2026-12-22")), by: parentB, now: now + 5)
        data.takeBackTimeOffConfirm(off, now: now + 8)
        #expect(data.timeOff("x")?.part == .fullDay)
    }

    @Test func aNotificationNamesItsEntry() throws {
        var data = household()
        let id = "8F1C2A60-1111-4222-8333-944455556666"
        let off = try must(data.addTimeOff(draft(.fullDay, on: sunday), id: id, by: parentA, now: now))
        data.answerTimeOff(off, yes: true, by: parentB, now: now)
        data.removeTimeOff(id, by: parentB, now: now + 1)
        let removed = try must(data.timeOff(id))
        #expect(TimeOffNews.entryID(TimeOffNews.asked(off).id) == id)
        #expect(TimeOffNews.entryID(TimeOffNews.given(off).id) == id)
        #expect(TimeOffNews.entryID(TimeOffNews.removed(removed).id) == id)
        #expect(TimeOffNews.entryID("nightAsk-2026-12-27-1-asked") == nil)
        #expect(TimeOffNews.entryID("timeOff-1-asked") == nil)
    }

    @Test func onlyTheAskedParentHasSomethingToAnswer() {
        var data = household()
        data.addTimeOff(draft(.fullDay, on: sunday), id: "x", by: parentA, now: now)
        let entries = data.timeOffEntries
        #expect(HouseholdData.timeOffToAnswer(entries, me: parentB, now: now).map(\.id) == ["x"])
        #expect(HouseholdData.timeOffToAnswer(entries, me: parentA, now: now).isEmpty)
        #expect(HouseholdData.timeOffToAnswer(entries, me: parentB, now: at(2026, 12, 28, 9)).isEmpty)
    }

    // MARK: Stored

    @Test func anEntryWithNoTimeInItIsRefused() {
        var data = household()
        let none = data.addTimeOff(hours(now, now), by: parentA, now: now)
        let backwards = data.addTimeOff(hours(now, now - 60), by: parentA, now: now)
        #expect(none == nil && backwards == nil)
        #expect(data.timeOffEntries.isEmpty)
    }

    @Test func aLongWhatForIsCut() throws {
        var data = household()
        var long = draft(.morning, on: sunday, what: String(repeating: "a", count: 200))
        let off = try must(data.addTimeOff(long, id: "x", by: parentA, now: now))
        #expect(off.what?.count == TimeOffDraft.wordsLimit)
        long.what = "   "
        let blank = try must(change(&data, "x", to: long, by: parentA, now: now))
        #expect(blank.what == nil)
    }

    @Test func itSurvivesTheFileAndNeverTouchesTheAlarms() throws {
        var data = household()
        let state = data.householdState
        let off = try must(data.addTimeOff(draft(.fullDay, on: sunday), id: "x", by: parentA, now: now))
        data.answerTimeOff(off, yes: true, by: parentB, now: now + 60)
        #expect(data.householdState == state)
        #expect(data.events.isEmpty)
        let read = try JSONDecoder().decode(HouseholdData.self, from: JSONEncoder().encode(data))
        #expect(read.timeOffEntries.map(\.status) == [.agreed])
        #expect(read.timeOffEntries.map(\.timeOff.part) == [.fullDay])
    }

    @Test func aPartFromANewerBuildReadsAsHours() throws {
        var data = household()
        let newer = TimeOffDraft(member: parentA, part: "nightOut", start: at(2026, 12, 22, 19), end: at(2026, 12, 22, 23))
        data.addTimeOff(newer, id: "x", by: parentA, now: now)
        #expect(data.timeOff("x")?.part.rawValue == "nightOut")
        #expect(timeOffBalance(data.timeOffEntries, range: .month, now: now, timeZone: london).taken[parentA] == .hours(4))
    }

    // MARK: Who had what (TO2 B)

    @Test func theSameAfternoonLoggedOnBothPhonesCountsOnce() {
        var data = household()
        let day = date("2026-12-20")
        data.addTimeOff(draft(.afternoon, on: day), by: parentA, now: now)
        data.addTimeOff(draft(.afternoon, on: day), by: parentB, now: now)
        data.addTimeOff(hours(at(2026, 12, 20, 13), at(2026, 12, 20, 15)), by: parentB, now: now)
        #expect(timeOffBalance(data.timeOffEntries, range: .month, now: now, timeZone: london).taken[parentA] == .hours(8))
    }

    @Test func timeOffGoingOnNowIsSplitAtNow() {
        var data = household()
        data.addTimeOff(draft(.fullDay, on: date("2026-12-23")), by: parentB, now: now)
        let balance = timeOffBalance(data.timeOffEntries, range: .month, now: now, timeZone: london)
        #expect(balance.taken[parentA] == .hours(2) && balance.booked[parentA] == .hours(12))
    }

    @Test func anEveningOverTheEndOfAMonthCountsInEach() {
        var data = household()
        data.addTimeOff(hours(at(2026, 11, 30, 20), at(2026, 12, 1, 1)), by: parentA, now: now)
        let entries = data.timeOffEntries
        #expect(timeOffBalance(entries, range: .month, now: now, timeZone: london).taken[parentA] == .hours(1))
        #expect(timeOffBalance(entries, range: .threeMonths, now: now, timeZone: london).taken[parentA] == .hours(5))
        #expect(timeOffBalance(entries, range: .month, now: at(2026, 11, 30, 23), timeZone: london).taken[parentA] == .hours(3))
        #expect(timeOffBalance(entries, range: .month, now: at(2026, 11, 30, 23), timeZone: london).booked[parentA] == .hours(1))
    }

    @Test func threeMonthsIsThisOneAndTheTwoBefore() {
        var data = household()
        for day in ["2026-09-30", "2026-10-01", "2026-12-01"] {
            data.addTimeOff(draft(.morning, on: date(day)), by: parentA, now: now)
        }
        let entries = data.timeOffEntries
        #expect(timeOffBalance(entries, range: .threeMonths, now: now, timeZone: london).taken[parentA] == .hours(14))
        #expect(timeOffBalance(entries, range: .all, now: now, timeZone: london).taken[parentA] == .hours(21))
    }

    @Test func theClockChangeCountsRealHours() {
        // 24 to 25 October 2026: 23:00 to 03:00 is five hours, as the clocks go back.
        var data = household()
        data.addTimeOff(hours(at(2026, 10, 24, 23), at(2026, 10, 25, 3)), by: parentA, now: now)
        #expect(timeOffBalance(data.timeOffEntries, range: .all, now: now, timeZone: london).taken[parentA] == .hours(5))
    }

    @Test func theBarMeetsAtTheMarkWhenTheyAreEven() {
        #expect(TimeOffBalance().share(of: parentA, against: parentB) == nil)
        #expect(TimeOffBalance(taken: [parentA: 7200, parentB: 7200]).share(of: parentA, against: parentB) == 0.5)
        let balance = TimeOffBalance(taken: [parentA: 3600, parentB: 10_800])
        #expect(balance.share(of: parentA, against: parentB) == 0.25)
        #expect(balance.difference(parentA, parentB) == balance.difference(parentB, parentA))
        #expect(balance.difference(parentA, parentB) == 7200)
    }

    // MARK: The calendar (TO1 A)

    @Test func aFullDayFillsItsBoxAndTheHalvesMeetInTheMiddle() {
        var data = household()
        data.addTimeOff(draft(.morning, on: sunday, for: parentA), by: parentB, now: now)
        data.addTimeOff(draft(.afternoon, on: sunday, for: parentB), by: parentA, now: now)
        let day = timeOffDay(sunday, data.timeOffEntries, now: now, timeZone: london, minimum: 0.3)
        #expect(day.blocks.map(\.top) == [0, 0.5] && day.blocks.map(\.bottom) == [0.5, 1])
        #expect(day.blocks.map(\.style) == [.booked, .booked])
        #expect(!day.sideBySide)
        let changed = date("2026-10-25")
        var october = household()
        october.addTimeOff(draft(.fullDay, on: changed), by: parentA, now: now)
        let box = timeOffDay(changed, october.timeOffEntries, now: now, timeZone: london, minimum: 0.3)
        #expect(box.blocks.map(\.top) == [0] && box.blocks.map(\.bottom) == [1] && box.blocks.map(\.style) == [.taken])
    }

    @Test func bothOffAtOnceSitSideBySide() {
        var data = household()
        data.addTimeOff(draft(.fullDay, on: sunday, for: parentA), by: parentB, now: now)
        data.addTimeOff(draft(.afternoon, on: sunday, for: parentB), by: parentA, now: now)
        #expect(timeOffDay(sunday, data.timeOffEntries, now: now, timeZone: london, minimum: 0.3).sideBySide)
    }

    @Test func aLateEveningShowsAtTheBottomAndNotOnTheNextDay() {
        var data = household()
        data.addTimeOff(hours(at(2026, 12, 19, 22), at(2026, 12, 20, 1)), by: parentA, now: now)
        let day = timeOffDay(date("2026-12-19"), data.timeOffEntries, now: now, timeZone: london, minimum: 0.25)
        #expect(day.blocks.map(\.top) == [0.75] && day.blocks.map(\.bottom) == [1])
        #expect(timeOffDay(date("2026-12-20"), data.timeOffEntries, now: now, timeZone: london, minimum: 0.25).entries.isEmpty)
    }

    @Test func aNightAwayShowsOnBothDays() {
        var data = household()
        data.addTimeOff(hours(at(2026, 12, 19, 18), at(2026, 12, 20, 10, 30)), by: parentA, now: now)
        let next = timeOffDay(date("2026-12-20"), data.timeOffEntries, now: now, timeZone: london, minimum: 0.1)
        #expect(next.blocks.map(\.top) == [0] && next.blocks.map(\.bottom) == [0.25])
    }

    @Test func aMonthStartsOnMonday() {
        // 1 December 2026 is a Tuesday; 1 February 2027 is a Monday.
        let december = timeOffMonth(date("2026-12-23"))
        #expect(december.count == 32 && december[0] == nil && december[1] == date("2026-12-01") && december.last == date("2026-12-31"))
        #expect(timeOffMonth(date("2027-02-10")).count == 28)
        #expect(date("2026-12-23").addingMonths(1) == date("2027-01-01"))
        #expect(date("2026-01-31").addingMonths(-2) == date("2025-11-01"))
    }

    @Test func theFormHearsOfTimeOffAlreadyThere() throws {
        var data = household()
        data.addTimeOff(draft(.morning, on: sunday, for: parentA), id: "a", by: parentB, now: now)
        data.addTimeOff(draft(.afternoon, on: sunday, for: parentB), id: "b", by: parentA, now: now)
        let entries = data.timeOffEntries
        let clashes = timeOffClashes(draft(.fullDay, on: sunday), with: entries, except: nil)
        #expect(clashes.same?.id == "a" && clashes.other?.id == "b")
        // The entry being changed doesn't clash with itself, and halves that meet don't overlap.
        let half = timeOffClashes(draft(.morning, on: sunday), with: entries, except: "a")
        #expect(half.same == nil && half.other == nil)
    }
}
