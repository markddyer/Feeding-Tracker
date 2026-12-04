#if FEEDING_DEV
import FeedingCore
import Foundation

/// Feeding Dev only: made-up states for screenshots in the watch simulator, with no phone. Launch
/// with `-sampleWatch` and `idle`, `running`, `other`, `bottleOnly`, `bottleRunning`, `amount`,
/// `faceStart`, `startChoice` (a breast-and-bottle watch's "Start a feed": Left, Right, Expressed,
/// Formula, `22-milk-type-at-start.md`), `breastfeedRunning`, `waiting`, `firstFeed`, `notSetUp`, `asleep` or `awake`; add
/// `-sampleLook night` for the night look, and `-sampleBreastfeeder YES` for "Breastfeed (Sam)" on
/// a bottle-only watch (design DD15). `asleep` and `awake` open on page two (sleep and nappy); `-watchPage 2`
/// opens any state there. Every state but `firstFeed` has a nappy 40 minutes ago. "Sam" is a
/// made-up name. `-sampleFeedAgo 185` puts the last feed that many minutes ago (100 by default),
/// to see the window bar at any moment; `-watchFaceGallery YES` shows the big watch face piece's
/// words and bar at four moments (`WatchFaceGallery`).
enum WatchSamples {
    private static var name: String? { UserDefaults.standard.string(forKey: "sampleWatch") }

    static func fromLaunchArguments(now: Date = Date()) -> WatchState? {
        guard let name else { return nil }
        let look: LookSetting = UserDefaults.standard.string(forKey: "sampleLook") == "night" ? .alwaysNight : .alwaysDay
        let ago = UserDefaults.standard.double(forKey: "sampleFeedAgo")
        let lastFeed = now.addingTimeInterval(-(ago > 0 ? ago : 100) * 60)
        var state = WatchState(madeAt: now, setUp: true, lastFeedStart: lastFeed,
                               previousFeedStart: lastFeed, lookSetting: look,
                               nextSide: .right, lastFormulaML: 90, lastExpressedML: 60, lastMilk: .formula,
                               myColour: "lavender")
        let started = now.addingTimeInterval(-(12 * 60 + 4))
        // Awake for 25 minutes after a sleep of 1h 50m, and a wet and dirty nappy 40 minutes ago.
        state.sleep = WatchSleep(id: "sample-sleep", start: now.addingTimeInterval(-135 * 60), end: now.addingTimeInterval(-25 * 60))
        state.lastNappy = WatchNappy(id: "sample-nappy", at: now.addingTimeInterval(-40 * 60), wee: true, poo: true)
        // Step 1 of `11-watch-parity.md`: a phone that understands the new taps, one medicine, a
        // bath yesterday, and the two parents ("Alex" wears this watch; both names are made up).
        state.capabilities = WatchCapability.all
        // The last feed, finished, for "Add to this feed" (`-watchScreen addToFeed`): the left
        // side logged, so it asks Right, Formula and Expressed.
        state.lastFeed = WatchLastFeed(id: "sample-last", start: lastFeed, end: lastFeed.addingTimeInterval(20 * 60),
                                       details: FeedDetails(breast: [BreastSegment(side: .left)]), mine: true)
        // `-sampleLastFeed bottle`: a formula bottle with both amounts, so "Add to this feed" has
        // nothing left to ask and shows its "Feed finished" card (with `-sampleWatch bottleOnly`).
        if UserDefaults.standard.string(forKey: "sampleLastFeed") == "bottle" {
            state.lastFeed?.details = FeedDetails(bottles: [Bottle(milk: .formula, ml: 120, madeUpML: 120)])
        }
        state.medicines = [WatchMedicine(name: "Vitamin D", lastGiven: now.addingTimeInterval(-12 * 3600))]
        state.lastBath = now.addingTimeInterval(-26 * 3600)
        state.me = MemberID(rawValue: "sample-alex")
        // Step 3: tonight's rota. `-sampleTonight` `me` (on duty), `other` (Sam took it), `asked`
        // (Sam asks), otherwise nobody on.
        let sam = MemberID(rawValue: "sample-sam")
        let me = MemberID(rawValue: "sample-alex")
        let tonightNight = state.currentNight(at: now)
        switch UserDefaults.standard.string(forKey: "sampleTonight") {
        case "me": state.tonight = WatchTonight(night: tonightNight, onDuty: me, noRota: false, taken: true, ask: .none, other: sam)
        case "other": state.tonight = WatchTonight(night: tonightNight, onDuty: sam, noRota: false, taken: true, ask: .none, other: sam)
        case "asked": state.tonight = WatchTonight(night: tonightNight, onDuty: sam, noRota: false, taken: false, ask: .askedOfMe, other: sam)
        default: state.tonight = WatchTonight(night: tonightNight, onDuty: nil, noRota: true, taken: false, ask: .none, other: sam)
        }
        state.members = [WatchMember(id: MemberID(rawValue: "sample-alex"), name: "Alex", colour: "lavender"),
                         WatchMember(id: MemberID(rawValue: "sample-sam"), name: "Sam", colour: "teal")]
        if UserDefaults.standard.bool(forKey: "sampleMedicines") {
            state.medicines = ["Vitamin D", "Infant paracetamol", "Gaviscon"].map {
                WatchMedicine(name: $0, lastGiven: now.addingTimeInterval(-3 * 3600))
            }
        }
        switch name {
        case "running":
            state.running = WatchFeed(id: "sample", startedAt: started, mine: true, byName: "", byColour: "lavender",
                                      side: .left, bottles: [])
            state.lastFeedStart = started
        case "other":
            state.running = WatchFeed(id: "sample", startedAt: started, mine: false, byName: "Sam", byColour: "teal",
                                      side: .left, bottles: [])
            state.lastFeedStart = started
        case "bottleOnly", "faceStart":
            state.bottleOnly = true
        case "breastfeedRunning":
            // "Breastfeed (Sam)" started on this bottle-only watch: Left and Right show.
            state.bottleOnly = true
            state.running = WatchFeed(id: "sample", startedAt: started, mine: true, byName: "", byColour: "lavender",
                                      side: nil, bottles: [], breastfeed: true)
            state.lastFeedStart = started
        case "bottleRunning", "amount":
            state.bottleOnly = true
            state.running = WatchFeed(id: "sample", startedAt: started, mine: true, byName: "", byColour: "lavender",
                                      side: nil, bottles: [Bottle(id: "sample-bottle", milk: .formula)])
            state.lastFeedStart = started
        case "firstFeed":
            state.lastFeedStart = nil
            state.previousFeedStart = nil
            state.sleep = nil
            state.lastNappy = nil
        case "asleep":
            state.sleep = WatchSleep(id: "sample-sleep", start: now.addingTimeInterval(-80 * 60))
        case "pumping":
            // This parent's pump running for 7 minutes on both sides (`20-live-pumping.md`).
            state.pumps = [WatchPump(id: "sample-pump", startedAt: now.addingTimeInterval(-7 * 60), side: .both, mine: true,
                                     byName: "", byColour: "lavender")]
            state.lastPumpLeftML = 50
            state.lastPumpRightML = 40
        case "notSetUp":
            state = WatchState(madeAt: now, setUp: false)
        default:
            break
        }
        if state.bottleOnly, UserDefaults.standard.bool(forKey: "sampleBreastfeeder") {
            state.breastfeeder = MemberID(rawValue: "sample-sam")
            state.breastfeederName = "Sam"
        }
        return state
    }

    /// The page the app opens on: page two for `asleep` and `awake`, or with `-watchPage 2`;
    /// page three with `-watchPage 3` (add `-sampleMedicines YES` for three medicines).
    static func page() -> WatchPage {
        let number = UserDefaults.standard.integer(forKey: "watchPage")
        if number == 3 { return .today }
        if number == 4 { return .lastNight }
        return name == "asleep" || name == "awake" || number == 2 ? .care : .feeds
    }

    /// `-sampleLastNight` with `card` (the morning card current), `factsOnly` (paused), `checking`,
    /// `away` (no answer from the phone), `nothing` (nothing logged) or `takenBack`: page 4's
    /// states (AI insights step 4). Open it with `-watchPage 4`; `-watchScreen lastNightCard` opens
    /// the card screen.
    static func lastNightCard(now: Date = Date()) -> WatchCard? {
        guard let kind = UserDefaults.standard.string(forKey: "sampleLastNight") else { return nil }
        let facts = [
            WatchCard.Fact(kind: .sleep, number: "3h 10m", words: "longest sleep logged", spoken: "Longest sleep logged, 3 hours 10 minutes"),
            WatchCard.Fact(kind: .feeds, number: "4", words: "feeds logged", spoken: "4 feeds logged"),
            WatchCard.Fact(kind: .nappies, number: "3", words: "nappies logged", spoken: "3 nappies logged"),
        ]
        let sections = [
            WatchCard.Section(title: "Last night", lines: ["The longest sleep logged was 3h 10m, from 00:40.", "4 feeds were logged in the night."],
                              patterns: ["Feeds were logged closer together after 02:00."]),
            WatchCard.Section(title: "Yesterday", lines: ["8 feeds and 6 wet nappies were logged."], patterns: []),
        ]
        let ends = now.addingTimeInterval(12 * 3600)
        switch kind {
        case "factsOnly": return WatchCard(mode: .factsOnly, why: "Paused. iPhone says why.", facts: facts, ends: ends)
        case "nothing": return WatchCard(mode: .card, facts: [], ends: ends)
        default: return WatchCard(mode: .card, facts: facts, sections: sections, medicines: ["Vitamin D · 09:05"],
                                  madeAt: now.addingTimeInterval(-30 * 60), ends: ends)
        }
    }

    static func lastNightCheck() -> PhoneLink.CardCheck {
        switch UserDefaults.standard.string(forKey: "sampleLastNight") {
        case "checking": .checking
        case "away": .unreachable
        case "takenBack": .takenBack
        default: .current
        }
    }

    /// `-watchScreen logged` (the Logged card after Wee), `pooDetails` (after Poo), `pump`
    /// (Pumping's first question) or `medicines` (the medicine list; add `-sampleMedicines YES`):
    /// the screens a tap opens, for screenshots.
    static var screen: String? { UserDefaults.standard.string(forKey: "watchScreen") }

    static func logged(now: Date = Date()) -> LoggedCard? {
        // `-watchScreen woke`: the card after Woke up, with "who got up" (step 3).
        if screen == "woke" {
            return LoggedCard(id: "sample-tap", entryID: "sample-sleep", title: "Woke up logged", at: now, mark: .awake,
                              undo: .undoWake(sleepID: "sample-sleep", wakeTap: "sample-tap"), gotUpEnd: now)
        }
        guard screen == "logged" else { return nil }
        return LoggedCard(id: "sample-tap", entryID: "sample-nappy", title: "Wee logged", at: now, mark: .nappy(wee: true, poo: false))
    }

    static func pooAsk() -> PooAsk? {
        // `pooConsistency` opens the same screen on its second step.
        screen == "pooDetails" || screen == "pooConsistency" ? PooAsk(nappyID: "sample-nappy", requestID: nil, card: nil) : nil
    }

    /// The amount screen, for `-sampleWatch amount`.
    static func question() -> AmountAsk? {
        guard name == "amount" else { return nil }
        return AmountAsk(feedID: "sample", bottles: [Bottle(id: "sample-bottle", milk: .formula)])
    }

    /// "Formula or expressed?", for `-sampleWatch faceStart`, and a breast-and-bottle watch's
    /// "Start a feed" for `startChoice`: as after Start feed on the watch face.
    static func milkAsk() -> Date? {
        name == "faceStart" || name == "startChoice" ? Date() : nil
    }

    /// `-sampleWatch waiting`: a tap kept while the phone is out of reach.
    static var showsWaiting: Bool { name == "waiting" }

    /// `-watchSendTest start` (or `startRight` for a start on the right side, `finish`, `sleep` for Fell asleep or Woke up, `nappy` for a wet
    /// and dirty nappy, `bath`, or `pooDetails` for a poo and then its colour and consistency):
    /// sends that tap two seconds after the link is up, to test the link with a
    /// paired phone simulator, where nothing can tap the watch.
    static func runSendTest(_ link: PhoneLink) {
        guard let test = UserDefaults.standard.string(forKey: "watchSendTest") else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            switch test {
            case "start":
                link.send(.start(feedID: UUID().uuidString, bottle: nil, bottleID: UUID().uuidString))
            case "startRight":
                // "Start a feed", then Right (`22-milk-type-at-start.md`), sent as the page sends it:
                // one start with its side, or the start then its side to an older phone.
                _ = link.sendStart(side: .right, now: Date())
            case "finish":
                if let running = link.shown?.running { link.send(.finish(feedID: running.id)) }
            case "sleep":
                if let command = link.shown?.sleepTap() { link.send(command) }
            case "nappy":
                link.send(.nappy(nappyID: UUID().uuidString, wee: true, poo: true))
            case "bath":
                // Step 1 of `11-watch-parity.md`: a new tap, with the phone's answer.
                link.send(.bath(id: UUID().uuidString))
            case "justFinished":
                // Step 2: a feed that just finished, then a side for it, which waits for the feed.
                let id = UUID().uuidString
                link.send(.justFinished(feedID: id, minutesAgo: 20))
                link.sendFeedExtra(.addSide(feedID: id, side: .left), feedID: id)
                link.sendFeedExtra(.addBottle(feedID: id, bottleID: UUID().uuidString, milk: .formula, ml: 40), feedID: id)
            case "pooDetails":
                // A poo, then its details, which wait for the poo on the phone.
                let id = UUID().uuidString
                let poo = link.send(.nappy(nappyID: id, wee: false, poo: true))
                link.send(.pooDetails(nappyID: id, colour: .yellow, consistency: .loose), after: poo)
            default:
                break
            }
        }
    }
}

import SwiftUI

/// `-watchFaceGallery YES`: the big watch face piece (`WatchLastFeedView`, rectangular) as it reads
/// at four moments after the sample's last feed, drawn with the same parts, for screenshots. Full
/// colour only: the simulator can't show a tinted face here.
struct WatchFaceGallery: View {
    let state: WatchState
    @Environment(\.watchLook) private var look

    static var isOn: Bool { UserDefaults.standard.bool(forKey: "watchFaceGallery") }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach([60.0, 185, 255, 760], id: \.self) { minutes in
                    if let last = state.lastFeedStart {
                        piece(at: last.addingTimeInterval(minutes * 60), last: last)
                    }
                }
            }
        }
    }

    private func piece(at now: Date, last: Date) -> some View {
        let palette = WatchPalette.of(look)
        return VStack(alignment: .leading, spacing: 2) {
            Text("Last feed \(GlanceText.elapsed(now.timeIntervalSince(last))) ago")
                .font(.system(.headline, design: .rounded).monospacedDigit())
                .foregroundStyle(palette.text)
            if let steps = state.windowSteps(at: now) {
                Text(steps.line(state.clock).main)
                    .font(.system(.body, design: .rounded).monospacedDigit())
                    .foregroundStyle(palette.text)
                WatchFaceBand(steps: steps, look: look)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.black)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.gray.opacity(0.4)))
    }
}
#endif
