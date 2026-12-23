#if FEEDING_DEV && targetEnvironment(simulator)
import AVFoundation
import FeedingCore
import FeedingInsights
import Foundation
import ImageIO
import UIKit

/// Simulator only: fills an empty store with a made-up day, to look at the screens. The names are
/// made up (the mockup's), with different first letters so the avatars differ.
/// Launch with `-sampleData YES`. Add `-sampleFeedInProgress` for a feed: `YES` (breast, running),
/// `bottle` (a formula bottle running), `other` (the other parent's feed running) or
/// `finishedForMe` (this parent's feed, finished by the other parent, waiting for its details).
/// Add `-sampleDuplicate YES` for the last feed and the last nappy logged on both phones, and
/// `-sampleNightAsk` with `fromOther`, `mine`, `declined`, `meOnDuty`, `noRota` or `takenByOther` for
/// an ask to take tonight. `-sampleBreastfeeder other` (or `me`, `nobody`) answers "Who breastfeeds?".
/// `-sampleCorrection YES` moves the last feed 15 minutes earlier, not sent yet.
/// `-sampleWindow open` (or `closed`, `alertsOff`) moves the window bar's times.
/// `-sampleInsightYes` (`me`, `other`, `both`, `otherOff`, `meOff`) gives AI insights' yeses, and
/// `-sampleWrong 2` that many "this was wrong" reports.
/// `-sampleTimeOff YES` (or `ask`, `declined`, `passed`, `none`) adds a month of time off
/// (`addTimeOff`).
/// Every sample day has sleeps, nappies and Vitamin D; the baby is asleep (1h 20m) unless
/// `-sampleSleep awake`, and the last nappy (40m ago) is a poo with no details yet.
enum SampleData {
    /// Time off round today: some that happened, some booked, one of this parent's waiting. `ask`
    /// adds Sam's ask in four days; `declined` a "Not then" to this parent; `passed` one of Sam's
    /// that nobody answered in time.
    private static func addTimeOff(_ kind: String, to data: inout HouseholdData, me: MemberID, other: MemberID, now: Date) {
        let zone = data.householdSettings.timeZone
        let today = PlainDate(now, in: zone)
        func add(_ id: String, _ member: MemberID, _ days: Int, _ part: TimeOffPart, _ hours: (Int, Int)? = nil, _ what: String? = nil,
                 by setter: MemberID? = nil, yes: Bool? = nil) {
            let day = today.adding(days: days)
            let span = part.span(on: day, in: zone) ?? (day.moment(at: TimeOfDay(hour: hours!.0)!, in: zone),
                                                        day.moment(at: TimeOfDay(hour: hours!.1)!, in: zone))
            let set = min(now.addingTimeInterval(-3600), span.0.addingTimeInterval(-86_400))
            let draft = TimeOffDraft(member: member, part: part, start: span.0, end: span.1, what: what)
            guard let off = data.addTimeOff(draft, id: id, by: setter ?? member, now: set) else { return }
            if let yes { data.answerTimeOff(off, yes: yes, by: member == me ? other : me, now: set.addingTimeInterval(60)) }
        }
        add("sample-1", me, -20, .hours, (19, 22), "Climbing", yes: true)
        add("sample-2", other, -17, .morning, yes: true)
        add("sample-3", me, -13, .hours, (19, 22), "Climbing", yes: true)
        add("sample-4", other, -10, .fullDay, nil, "Golf", yes: true)
        add("sample-5", me, -6, .afternoon, nil, "Lunch out", yes: true)
        add("sample-6", other, -3, .hours, (18, 20), "Pub", yes: true)
        add("sample-7", me, -2, .morning, nil, "Lie-in", yes: true)
        add("sample-8", other, 2, .morning, nil, "Bike ride", yes: true)
        add("sample-9", me, 2, .afternoon, nil, nil, by: other)
        add("sample-10", me, 6, .hours, (19, 22), "Climbing")
        switch kind {
        case "ask": add("sample-ask", other, 4, .fullDay, nil, "Spa day")
        case "declined": add("sample-declined", me, 3, .fullDay, nil, nil, yes: false)
        case "passed": add("sample-passed", other, -1, .afternoon)
        default: break
        }
    }

    @MainActor
    static func loadIfAsked(into store: HouseholdStore) {
        let defaults = UserDefaults.standard
        // `-sampleDataFresh YES` starts again from an empty store (the UI tests' audit uses it).
        if defaults.bool(forKey: "sampleDataFresh") {
            store.change { $0 = HouseholdData() }
        }
        guard defaults.bool(forKey: "sampleData"), store.data.events.isEmpty else { return }
        let me: MemberID = "simulator-parent"
        let other: MemberID = "other-parent"
        let now = Date()
        let zone = TimeZone.current.identifier
        store.change { data in
            data.put(PlainRecord(type: .baby, name: "sample-baby", modifiedAt: now,
                                 payload: try? PayloadCoder.encode(BabyPayload(name: "Baby",
                                                                               birthDate: PlainDate(now, in: .current).adding(days: -Self.babyAgeDays)))))
            data.put(PlainRecord(type: .member, name: me.rawValue, modifiedAt: now,
                                 payload: try? PayloadCoder.encode(MemberPayload(displayName: "Alex", colour: "sunflower"))))
            data.put(PlainRecord(type: .member, name: other.rawValue, modifiedAt: now,
                                 payload: try? PayloadCoder.encode(MemberPayload(displayName: "Sam", colour: "teal"))))
            // `-sampleNightAsk noRota`: no rota yet, so nobody is on and both phones alert.
            // `takenByOther`: no rota either, and Sam took tonight after this parent asked.
            // Sam is on tonight: the rota starts on the night that is on now, so after midnight it is
            // still the night that began the evening before (a calendar date made it this parent's).
            if !["noRota", "takenByOther"].contains(defaults.string(forKey: "sampleNightAsk")) {
                data.putSetting(Rota(startDate: data.householdSettings.tonight(at: now), firstOnDuty: other, secondOnDuty: me),
                                key: SettingKey.rota, now: now)
            }

            if let timeOff = defaults.string(forKey: "sampleTimeOff"), timeOff != "none" {
                addTimeOff(timeOff, to: &data, me: me, other: other, now: now)
            }

            func feed(hoursAgo: Double, by member: MemberID, _ details: FeedDetails, minutes: Double = 25) {
                let start = now.addingTimeInterval(-hoursAgo * 3600)
                data.add(kind: .feed, babyID: "sample-baby", startedAt: start, endedAt: start.addingTimeInterval(minutes * 60),
                         payload: EventPayload(feed: details), by: member, timeZoneID: zone, now: start)
            }
            feed(hoursAgo: 13, by: me, FeedDetails(breast: [BreastSegment(side: .left, durationSeconds: 900)]))
            feed(hoursAgo: 10, by: other, FeedDetails(bottles: [Bottle(milk: .expressed, ml: 90)]))
            feed(hoursAgo: 7, by: me, FeedDetails(breast: [BreastSegment(side: .right, durationSeconds: 600)],
                                                 bottles: [Bottle(milk: .formula, ml: 30)]))
            feed(hoursAgo: 4.5, by: other, FeedDetails(bottles: [Bottle(milk: .formula, ml: 60)]))
            // Two feeds close together before the last one, as in a busy evening.
            feed(hoursAgo: 2 + 45.0 / 60, by: me, FeedDetails(breast: [BreastSegment(side: .left, durationSeconds: 720)]), minutes: 12)
            feed(hoursAgo: 2 + 15.0 / 60, by: me, FeedDetails(breast: [BreastSegment(side: .right, durationSeconds: 600)]), minutes: 10)
            feed(hoursAgo: 1 + 40.0 / 60, by: other,
                 FeedDetails(breast: [BreastSegment(side: .left, durationSeconds: 720), BreastSegment(side: .right, durationSeconds: 480)],
                             bottles: [Bottle(milk: .formula, ml: 30)]))
            if defaults.bool(forKey: "sampleDuplicate") {
                // This phone logged the last feed too, 2 minutes after the other phone did.
                feed(hoursAgo: 1 + 38.0 / 60, by: me, FeedDetails(breast: [BreastSegment(side: .left, durationSeconds: 660)]), minutes: 20)
            }
            // Sleeps, nappies, Vitamin D and weights (06-more-than-feeds.md), on every sample day.
            // `-sampleSleep awake` ends the last sleep 25 minutes ago; otherwise the baby is asleep.
            func care(dayBack: Int) {
                let base = Double(dayBack) * 24
                let sleeps: [(Double, Double)] = [(23.6, 21.5), (19.2, 17.0), (15.8, 14.6), (12.4, 11.0), (8.9, 7.1),
                                                  (6.4, 4.9), (4.4, 2.9)]
                for (from, to) in sleeps {
                    let start = now.addingTimeInterval(-(base + from) * 3600)
                    data.add(kind: .sleep, babyID: "sample-baby", startedAt: start, endedAt: now.addingTimeInterval(-(base + to) * 3600),
                             payload: EventPayload(), by: dayBack.isMultiple(of: 2) ? me : other, timeZoneID: zone, now: start)
                }
                let nappies: [(Double, Bool, Bool, PooColour?, PooConsistency?)] = [
                    (22.8, true, false, nil, nil), (18.9, true, true, .yellow, .loose), (15.1, true, false, nil, nil),
                    (11.7, true, false, nil, nil), (8.2, true, true, .yellow, nil), (5.0, true, false, nil, nil),
                    (2.2, true, Double(dayBack).truncatingRemainder(dividingBy: 2) == 0, nil, nil),
                ]
                for (hoursAgo, wee, poo, colour, consistency) in nappies {
                    let at = now.addingTimeInterval(-(base + hoursAgo) * 3600)
                    data.add(kind: .nappy, babyID: "sample-baby", startedAt: at,
                             payload: EventPayload(nappy: NappyDetails(wee: wee, poo: poo, colour: colour, consistency: consistency)),
                             by: dayBack.isMultiple(of: 2) ? other : me, timeZoneID: zone, now: at)
                }
                let vitamin = now.addingTimeInterval(-(base + 3.3) * 3600)
                data.addMedicine(babyID: "sample-baby", MedicineDetails(name: "Vitamin D"), at: vitamin, by: me, timeZoneID: zone, now: vitamin)
            }
            care(dayBack: 0)
            if defaults.string(forKey: "sampleSleep") != "awake" {
                // Asleep for the last 1h 20m.
                data.startSleep(babyID: "sample-baby", startedAt: now.addingTimeInterval(-80 * 60), by: other, timeZoneID: zone,
                                now: now.addingTimeInterval(-80 * 60))
            } else {
                let start = now.addingTimeInterval(-100 * 60)
                data.add(kind: .sleep, babyID: "sample-baby", startedAt: start, endedAt: now.addingTimeInterval(-25 * 60),
                         payload: EventPayload(), by: other, timeZoneID: zone, now: start)
            }
            // `-sampleWindow open` (or `closed`, `alertsOff`): window times that put the last feed's
            // 1h 40m inside the feeding window, or after it closed, for the window bar's screenshots.
            switch defaults.string(forKey: "sampleWindow") {
            case "open":
                data.updateHouseholdSettings(by: me, now: now) { $0.window.opensAfter = 3600; $0.window.closesAfter = 3 * 3600 }
            case "closed":
                data.updateHouseholdSettings(by: me, now: now) { $0.window.opensAfter = 30 * 60; $0.window.closesAfter = 80 * 60 }
            case "alertsOff":
                data.updateHouseholdSettings(by: me, now: now) { $0.window.alertsEnabled = false }
            default: break
            }
            // `-sampleGrowthChart girls` (or `boys`, `off`): the growth chart's lines (`18-feeds-per-kilo.md`, FP1 C).
            if let chart = defaults.string(forKey: "sampleGrowthChart").flatMap(GrowthChart.init(rawValue:)) {
                data.setGrowthChart(chart, now: now)
            }
            switch defaults.string(forKey: "sampleBreastfeeder") {
            case "other": data.setBreastfeeder(.member(other), now: now)
            case "me": data.setBreastfeeder(.member(me), now: now)
            case "nobody": data.setBreastfeeder(.nobody, now: now)
            default: break
            }
            // `-sampleInsightYes me` (or `other`, `both`, `otherOff`, `meOff`): AI insights' yeses (step 2 D12).
            let yeses: [(MemberID, Bool)] = switch defaults.string(forKey: "sampleInsightYes") {
            case "me": [(me, true)]
            case "other": [(other, true)]
            case "both": [(me, true), (other, true)]
            case "otherOff": [(me, true), (other, false)]
            case "meOff": [(me, false), (other, true)]
            default: []
            }
            for (member, yes) in yeses { data.setInsightYes(yes, member: member, now: now) }
            // `-sampleWrong 2`: that many "this was wrong" reports in the last hours (two pause it, A7).
            for hour in 0..<defaults.integer(forKey: "sampleWrong") {
                data.reportWrongCard(now: now.addingTimeInterval(-Double(hour + 1) * 3600))
            }
            // A poo 40 minutes ago with no details yet: the Nappy tile offers "Add details".
            let lastNappy = now.addingTimeInterval(-40 * 60)
            data.add(kind: .nappy, babyID: "sample-baby", startedAt: lastNappy,
                     payload: EventPayload(nappy: NappyDetails(wee: true, poo: true)), by: me, timeZoneID: zone, now: lastNappy)
            if defaults.bool(forKey: "sampleDuplicate") {
                // The other phone logged that nappy too, 2 minutes later (D12 A: shown once).
                let copy = lastNappy.addingTimeInterval(120)
                data.add(kind: .nappy, babyID: "sample-baby", startedAt: copy,
                         payload: EventPayload(nappy: NappyDetails(wee: true, poo: true)), by: other, timeZoneID: zone, now: copy)
            }
            for (daysAgo, grams, length, head) in [(26, 3400, 510, 350), (21, 3180, nil, nil), (16, 3350, nil, nil),
                                                   (12, 3520, 525, 360), (5, 3850, nil, nil)] as [(Int, Int, Int?, Int?)] {
                let at = now.addingTimeInterval(-Double(daysAgo) * 86400 + 3600)
                data.addGrowth(babyID: "sample-baby", GrowthDetails(weightGrams: grams, lengthMM: length, headMM: head), at: at,
                               by: other, timeZoneID: zone, now: at)
            }
            let pumpStart = now.addingTimeInterval(-3 * 3600)
            data.add(kind: .pump, babyID: "sample-baby", startedAt: pumpStart, endedAt: pumpStart.addingTimeInterval(20 * 60),
                     payload: EventPayload(pump: PumpDetails(side: .both, leftML: 50, rightML: 40)), by: other, timeZoneID: zone, now: pumpStart)
            // `-sampleWeek YES`: six more made-up days before these, for the Graphs tab
            // (`-sampleWeek 30` for thirty).
            let extraDays = defaults.integer(forKey: "sampleWeek") > 0 ? defaults.integer(forKey: "sampleWeek")
                : defaults.bool(forKey: "sampleWeek") ? 6 : 0
            if extraDays > 0 {
                let jitter = [0, 0.3, -0.2, 0.5, 0, -0.4, 0.2, 1.8, 0, 0.1]
                for dayBack in 1...extraDays {
                    for k in 0..<(7 + dayBack % 3) {
                        let hoursAgo = 13.5 + Double(dayBack - 1) * 24 + Double(k) * 2.6 + jitter[k]
                        let who = k.isMultiple(of: 2) ? me : other
                        switch k % 3 {
                        case 0:
                            feed(hoursAgo: hoursAgo, by: who, FeedDetails(breast: [
                                BreastSegment(side: .left, durationSeconds: 540 + dayBack * 60),
                                BreastSegment(side: .right, durationSeconds: 420 + (dayBack % 2) * 180)]))
                        case 1:
                            feed(hoursAgo: hoursAgo, by: who, FeedDetails(bottles: [Self.sampleBottle(.formula, ml: 60 + 10 * (dayBack % 3), k: k)]))
                        default:
                            feed(hoursAgo: hoursAgo, by: who, FeedDetails(breast: [BreastSegment(side: .right, durationSeconds: 360)],
                                                                          bottles: [Self.sampleBottle(.expressed, ml: 40 + 10 * (dayBack % 2), k: k)]))
                        }
                    }
                    care(dayBack: dayBack)
                    let pump = now.addingTimeInterval(-(Double(dayBack) * 24 + 3) * 3600)
                    data.add(kind: .pump, babyID: "sample-baby", startedAt: pump, endedAt: pump.addingTimeInterval(20 * 60),
                             payload: EventPayload(pump: PumpDetails(side: .both, leftML: 40 + dayBack * 5, rightML: 45)),
                             by: other, timeZoneID: zone, now: pump)
                }
            }
            switch defaults.string(forKey: "sampleFeedInProgress") {
            case "YES", "breast":
                // Left for 8 minutes, then Right running for 4 (the mockup's feed).
                let id = data.startFeed(babyID: "sample-baby", side: .left, by: me, timeZoneID: zone, now: now.addingTimeInterval(-12 * 60))
                data.switchSide(id, to: .right, by: me, now: now.addingTimeInterval(-4 * 60))
            case "bottle":
                data.startFeed(babyID: "sample-baby", side: nil, bottle: .formula, by: me, timeZoneID: zone, now: now.addingTimeInterval(-6 * 60))
            case "other":
                data.startFeed(babyID: "sample-baby", side: .left, by: other, timeZoneID: zone, now: now.addingTimeInterval(-9 * 60))
            case "finishedForMe":
                // This parent's feed, finished by the other parent, waiting for its details.
                let bottleOnly = defaults.string(forKey: FeedingStyle.storageKey) == FeedingStyle.bottleOnly.rawValue
                let id = data.startFeed(babyID: "sample-baby", side: nil, bottle: bottleOnly ? .formula : nil, by: me,
                                        timeZoneID: zone, now: now.addingTimeInterval(-25 * 60))
                data.finishFeed(id, by: other, now: now.addingTimeInterval(-5 * 60))
            default:
                break
            }
            // `-samplePumpRunning both` (or `left`, `right`): this parent's pump running for 7
            // minutes; `other`: the other parent's, on both sides (`20-live-pumping.md`).
            if let running = defaults.string(forKey: "samplePumpRunning") {
                let side = PumpSide(rawValue: running) ?? .both
                data.startPump(babyID: "sample-baby", side: side, by: running == "other" ? other : me, timeZoneID: zone,
                               now: now.addingTimeInterval(-7 * 60))
            }
            // An ask to take tonight: `fromOther` (Sam asks this parent: the card), `mine` (this
            // parent asked, no answer yet), `declined` (Sam said not tonight) or `meOnDuty` (this
            // parent is on tonight, with the button to ask).
            let tonight = data.householdSettings.tonight(at: now)
            let ask = defaults.string(forKey: "sampleNightAsk")
            if let ask, ["fromOther", "mine", "declined", "meOnDuty"].contains(ask) {
                let asker = ask == "fromOther" ? other : me
                data.claimNight(tonight, by: asker, now: now.addingTimeInterval(-3600))
                if ask != "meOnDuty" {
                    data.askNight(tonight, by: asker, now: now.addingTimeInterval(-300))
                }
                if ask == "declined" {
                    data.declineAsk(tonight, by: other, now: now.addingTimeInterval(-120))
                }
            }
            if ask == "takenByOther" {
                data.askNight(tonight, by: me, now: now.addingTimeInterval(-300))
                data.claimNight(tonight, by: other, now: now.addingTimeInterval(-120))
            }
            // `-sampleCorrection YES`: this parent moved the last feed 15 minutes earlier two
            // minutes ago, and it hasn't been sent (`FeedCorrection`). Sam is on tonight; Home says
            // so when the alert falls at night.
            if defaults.bool(forKey: "sampleCorrection"),
               let last = data.allEvents.filter(\.isLiveFeed).max(by: { $0.startedAt < $1.startedAt }) {
                data.edit(last.id, by: me, now: now.addingTimeInterval(-120)) { $0.event.startedAt -= 900 }
            }
            if defaults.bool(forKey: "sampleInsightCard") {
                addInsightCards(&data, me: me, other: other, now: now)
            } else if defaults.bool(forKey: "samplePassagesTicked") {
                // `-samplePassagesTicked YES`: every NHS passage ticked by Sam today, with AI insights
                // off (the NHS links on the forms, AI insights step 4, show either way).
                let today = PlainDate(now, in: data.householdSettings.timeZone)
                for passage in NHSPassages.all {
                    for id in [passage.id] + passage.summaries.map(\.id) {
                        data.setPassageCheck(id, checkedOn: today, by: other, now: now)
                    }
                }
                // And the feed guides beside "Bottles through the day" (FP3), when the build has them.
                for guide in FeedGuides.all { data.setPassageCheck(guide.id, checkedOn: today, by: other, now: now) }
            }
        }
        if defaults.bool(forKey: "sampleFirsts") {
            addFirsts(into: store, me: me, other: other, now: now)
        }
    }

    /// `-sampleInsightCard YES` (AI insights, AI11): both parents' yes, every NHS passage ticked, and
    /// a made-up card for this morning and, with `-sampleWeek 30`, for "This week": choices as the
    /// AI might make them, passed by the same checker. No AI runs.
    static func addInsightCards(_ data: inout HouseholdData, me: MemberID, other: MemberID, now: Date) {
        let babyID = "sample-baby"
        let zone = data.householdSettings.timeZone
        data.setInsightYes(true, member: me, now: now)
        data.setInsightYes(true, member: other, now: now)
        let today = PlainDate(now, in: zone)
        for passage in NHSPassages.all {
            for id in [passage.id] + passage.summaries.map(\.id) {
                data.setPassageCheck(id, checkedOn: today, by: other, now: now)
            }
        }
        for kind in CardKind.allCases {
            guard case .make(let job, _) = InsightCards.plan(kind, data: data, babyID: babyID, me: me, participants: [me, other],
                                                             tries: LocalCardTries(), now: now) else { continue }
            let period = job.request.period
            let sheet = data.insightFacts(babyID: babyID, now: now)
            let day = period.days.last
            var wanted = [FactRef(.day(day), .feeds), FactRef(.day(day), .wees), FactRef(.day(day), .sleep)]
            if let night = period.nights?.last {
                wanted = [FactRef(.night(night), .feeds), FactRef(.night(night), .longestSleep)] + wanted
            }
            let facts = wanted.filter { CardWording.fact($0, facts: sheet, timeZone: zone) != nil }
            let passages = job.request.passages.prefix(1).map { PassageChoice($0.id, summary: $0.summaries.first?.id) }
            let steady = PatternChoice(.steady, .feeds, recent: DateSpan(day.adding(days: -3), day))
            for patterns in [[steady], []] {
                let choices = CardChoices(facts: facts, patterns: patterns, passages: passages)
                if case (.accepted, let card?) = InsightCards.accept(choices, job: job, data: data, babyID: babyID, now: now) {
                    data.storeInsightCard(card, now: now)
                    break
                }
            }
        }
    }

    /// The made-up baby's age in days: 12, or `-sampleBabyAge <days>` (the feed guides' ages, FP3).
    static var babyAgeDays: Int {
        let days = UserDefaults.standard.integer(forKey: "sampleBabyAge")
        return days > 0 ? days : 12
    }

    /// A made-up week's bottle. With `-sampleMadeUp YES` (`18-feeds-per-kilo.md`, FP5) it has a
    /// made-up amount too: the expressed ones all gone, the formula ones with 20 ml left.
    static func sampleBottle(_ milk: MilkKind, ml: Int, k: Int) -> Bottle {
        guard UserDefaults.standard.bool(forKey: "sampleMadeUp") else { return Bottle(milk: milk, ml: ml) }
        let left = k % 3 == 1 ? 20 : 0
        return Bottle(milk: milk, ml: ml, madeUpML: ml + left)
    }

    /// `-sampleFirsts YES`: the baby born nine weeks ago, and four made-up firsts for the Journal:
    /// one with a drawn picture and +0, one with a picture, one whose photo is still coming, and
    /// one on the day of birth with no photo. Drawings only, never a real photo (`DESIGN.md`).
    @MainActor
    private static func addFirsts(into store: HouseholdStore, me: MemberID, other: MemberID, now: Date) {
        let zone = TimeZone.current
        let born = PlainDate(now, in: zone).adding(days: -63)
        let day = { (offset: Int, hour: Int) -> Date in
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let date = born.adding(days: offset)
            return calendar.date(from: DateComponents(year: date.year, month: date.month, day: date.day, hour: hour))!
        }
        let files = MediaFiles.appGroup()
        let laugh = "sample-photo-laugh", smile = "sample-photo-smile", smileTwo = "sample-photo-smile-2"
        let video = "sample-video-laugh"
        if let files {
            // One wide and one tall, as phone photos are, so a tile that lets a photo set its own
            // size shows at once.
            drawPicture(face: true, width: 1200, height: 900, into: files, id: laugh)
            drawPicture(face: false, width: 900, height: 1200, into: files, id: smile)
            // A second photo on "First smile", for the slots, "+1" and "1 of 2".
            drawPicture(face: true, width: 1000, height: 1000, into: files, id: smileTwo)
            // A short made-up clip as the second item on "First laugh", for the play mark and
            // playback (step 2). Written a moment after launch.
            Task { await writeClip(into: files, id: video) }
        }
        // `-sampleNoBirthDate YES`: the same firsts with no birth date (months, no ages).
        let birthDate: PlainDate? = UserDefaults.standard.bool(forKey: "sampleNoBirthDate") ? nil : born
        store.change { data in
            data.put(PlainRecord(type: .baby, name: "sample-baby", modifiedAt: now,
                                 payload: try? PayloadCoder.encode(BabyPayload(name: "Baby", birthDate: birthDate))))
            data.addMilestone(id: "sample-first-cuddle", babyID: "sample-baby", title: "First cuddle", at: day(0, 15),
                              by: me, timeZoneID: zone.identifier, now: now)
            data.addMilestone(id: "sample-first-trip", babyID: "sample-baby", title: "First trip out", media: ["sample-photo-coming"],
                              at: day(16, 11), by: other, timeZoneID: zone.identifier, now: now)
            data.addMilestone(id: "sample-first-smile", babyID: "sample-baby", title: "First smile",
                              note: "At the morning feed, after the left side. Then three more!", media: [smile, smileTwo],
                              at: day(44, 7), by: me, timeZoneID: zone.identifier, now: now)
            data.addMilestone(id: "sample-first-laugh", babyID: "sample-baby", title: "First laugh", media: [laugh, video],
                              at: day(60, 18), by: other, timeZoneID: zone.identifier, now: now)
            data.endUndoWindows()
        }
    }

    /// A three-second clip of changing colour, as the journal keeps a video (MP4), with its still.
    @MainActor
    private static func writeClip(into files: MediaFiles, id: String) async {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("sample-\(id).mp4")
        try? FileManager.default.removeItem(at: work)
        guard let writer = try? AVAssetWriter(outputURL: work, fileType: .mp4) else { return }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 640, AVVideoHeightKey: 480,
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 640, kCVPixelBufferHeightKey as String: 480,
        ])
        writer.add(input)
        guard writer.startWriting() else { return }
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<30 {
            while !input.isReadyForMoreMediaData { try? await Task.sleep(for: .milliseconds(5)) }
            var buffer: CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool else { return }
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let pixels = buffer else { return }
            CVPixelBufferLockBaseAddress(pixels, [])
            memset(CVPixelBufferGetBaseAddress(pixels), Int32(120 + frame * 4), CVPixelBufferGetDataSize(pixels))
            CVPixelBufferUnlockBaseAddress(pixels, [])
            adaptor.append(pixels, withPresentationTime: CMTime(value: Int64(frame), timescale: 10))
        }
        input.markAsFinished()
        await writer.finishWriting()
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: work))
        generator.maximumSize = CGSize(width: 400, height: 400)
        let still = FileManager.default.temporaryDirectory.appendingPathComponent("sample-\(id).jpg")
        if let image = try? await generator.image(at: .zero).image, MediaStore.writeJPEG(image, to: still, quality: 0.8) {
            try? files.keepThumbnail(from: still, for: id)
        }
        try? files.keepFile(from: work, for: id)
        AppModel.shared.media.noteFileChanged(id)
    }

    /// A simple drawn picture (a face, or a sky and a hill), as the mockups' drawings.
    private static func drawPicture(face: Bool, width: Int, height: Int, into files: MediaFiles, id: String) {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return }
        let side = min(width, height)
        let s = CGFloat(side) / 120
        // The drawing sits in the middle square; the background and the ground fill the whole picture.
        let middle = { context.translateBy(x: CGFloat(width - side) / 2, y: CGFloat(height - side) / 2) }
        func colour(_ hex: Int) -> CGColor {
            CGColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        if face {
            context.setFillColor(colour(0xF6C9A8)); context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.setFillColor(colour(0x9CC3E6)); context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: 28 * s))
            middle()
            context.setFillColor(colour(0xFBE3CF)); context.fillEllipse(in: CGRect(x: 30 * s, y: 32 * s, width: 60 * s, height: 60 * s))
            context.setFillColor(colour(0x5A3A2A))
            context.fillEllipse(in: CGRect(x: 47 * s, y: 63 * s, width: 6 * s, height: 6 * s))
            context.fillEllipse(in: CGRect(x: 67 * s, y: 63 * s, width: 6 * s, height: 6 * s))
            context.setStrokeColor(colour(0x5A3A2A)); context.setLineWidth(3 * s); context.setLineCap(.round)
            context.move(to: CGPoint(x: 48 * s, y: 54 * s))
            context.addQuadCurve(to: CGPoint(x: 72 * s, y: 54 * s), control: CGPoint(x: 60 * s, y: 42 * s))
            context.strokePath()
        } else {
            context.setFillColor(colour(0xCFE6F7)); context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.setFillColor(colour(0x9BC98A)); context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: 34 * s))
            middle()
            context.setFillColor(colour(0xF7D774)); context.fillEllipse(in: CGRect(x: 80 * s, y: 82 * s, width: 24 * s, height: 24 * s))
            context.setFillColor(colour(0xE79A7E)); context.fill(CGRect(x: 34 * s, y: 28 * s, width: 40 * s, height: 22 * s))
        }
        guard let image = context.makeImage() else { return }
        let folder = FileManager.default.temporaryDirectory
        let file = folder.appendingPathComponent("\(id)-file.jpg"), thumbnail = folder.appendingPathComponent("\(id)-thumb.jpg")
        let small = MediaStore.upright(CGImageSourceCreateWithData(UIImage(cgImage: image).jpegData(compressionQuality: 0.9)! as CFData, nil)!,
                                       longSide: MediaSizes.thumbnailLongSide)
        guard MediaStore.writeJPEG(image, to: file, quality: 0.85), let small, MediaStore.writeJPEG(small, to: thumbnail, quality: 0.8) else { return }
        try? files.keepFile(from: file, for: id)
        try? files.keepThumbnail(from: thumbnail, for: id)
    }
}
#endif
