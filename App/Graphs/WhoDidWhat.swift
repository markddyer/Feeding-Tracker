import FeedingCore
import SwiftUI

// The "who did what" page (`09-who-does-what.md`, R1 and the design review): each parent's part,
// side by side, as facts. Never a winner, a score word, red or green; both phones see the same,
// with the household's owner on the left (2C). Every number opens the list behind it (X2), drawn
// from the same items (`WhoDidIt`), so a number always equals its list.

/// The page's ranges (design 1C). Each phone remembers the last one; the page opens on 7 days.
enum SharePageRange: String, CaseIterable {
    case day, week, fourWeeks, all

    func range(day: PlainDate) -> ShareRange {
        switch self {
        case .day: .day(day)
        case .week: .lastDays(7)
        case .fourWeeks: .lastDays(28)
        case .all: .all
        }
    }
}

/// Who sits where (2C): the household's owner on the left on both phones, the other parent on the
/// right; anyone else is "Other" (2D).
struct ShareSides: Equatable {
    var left: MemberID?
    var right: MemberID?
    var names: [MemberID: String]
    var colours: [MemberID: ParentColour]

    @MainActor static func current() -> ShareSides {
        let model = AppModel.shared
        let names = model.memberNames
        let members = names.keys.sorted()
        let owner = model.sync.householdOwner.flatMap { members.contains($0) ? $0 : nil }
        let left = owner ?? members.first
        return ShareSides(left: left, right: members.first { $0 != left }, names: names, colours: model.memberColours)
    }

    func name(_ member: MemberID?) -> String {
        guard let member else { return "Other" }
        return names[member] ?? "Other"
    }

    func mark(_ member: MemberID?) -> Color {
        guard let member, let colour = colours[member] else { return Theme.stone }
        return colour.mark
    }

    func colour(_ member: MemberID) -> ParentColour { colours[member] ?? .stone }

    /// True for a member who is neither side: their part is "Other".
    func isOther(_ member: MemberID) -> Bool { member != left && member != right }
}

/// The list behind one number (X2, DD10): one line, one parent (or "Other"), one range.
///
/// Its links name their screen (`NavigationLink { ShareEntriesList(...) }`), never a value: the
/// Graphs tab opens its graph pages from a binding (`navigationDestination(item:)`), and a value
/// pushed on the same stack was taken off again at once (on the phone, 21 Nov 2026).
struct ShareListRequest: Hashable {
    var kind: ShareKind
    /// Nil with `others` false: every parent.
    var member: MemberID?
    var others = false
    var range: ShareRange
    var rangeTitle: String
    /// A time number ("Feeding time"): each row shows the time it added.
    var time = false
}

// MARK: - The tile on Graphs

/// The tile at the top of Graphs (DD3, DD9): the 7 nights that have begun, a bar of night jobs each
/// (`23-night-hours-and-night-jobs.md`, NJ4 C); tap anywhere for the page.
struct WhoDidWhatTile: View {
    let who: WhoDidIt
    let today: PlainDate
    let zone: TimeZone

    var body: some View {
        NavigationLink {
            WhoDidWhatPage()
        } label: {
            Tile {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(ShareText.tileTitle)
                            .feedText(.label)
                            .foregroundStyle(Theme.textMuted)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Theme.textMuted)
                    }
                    NightBars(who: who, evenings: NightBars.evenings(who), zone: zone, sides: ShareSides.current())
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens who did what")
    }
}

// MARK: - The page

struct WhoDidWhatPage: View {
    private let model = AppModel.shared
    @AppStorage("share.range") private var rangeName = SharePageRange.week.rawValue
    /// "Who breastfeeds?" shows once per phone (2A).
    @AppStorage("share.breastfeederAsked") private var breastfeederAsked = false
    /// Days back from today in the Day view. Feeding Dev's screenshots can start on another day
    /// with `-share.dayOffset 1`; nothing else sets it.
    @State private var dayOffset = max(0, UserDefaults.standard.integer(forKey: "share.dayOffset"))
    @State private var askingBreastfeeder = false
    @State private var width: CGFloat = 0

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let data = model.store.data
            let zone = data.householdSettings.timeZone
            let who = data.whoDidIt(babyID: model.baby?.name ?? "", now: context.date)
            let today = PlainDate(context.date, in: zone)
            let pageRange = SharePageRange(rawValue: rangeName) ?? .week
            let day = today.adding(days: -dayOffset)
            let range = pageRange.range(day: day)
            let sides = ShareSides.current()
            let facts = who.facts(range)
            let night = pageRange == .day ? who.night(day, jobs: true) : nil
            // On 7 days the nights' columns and their lines end at the latest night that has begun
            // (NJ5 B), so a column and its lines always count the same nights.
            let nightRange: ShareRange = pageRange == .week ? .lastNights(ending: who.latestNight, count: 7) : range
            let nightFacts = pageRange == .week ? who.facts(nightRange) : facts
            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    SyncCheckBanner(now: context.date, zone: zone)
                    Picker("Time shown", selection: $rangeName) {
                        ForEach(SharePageRange.allCases, id: \.rawValue) { range in
                            Text(ShareText.rangeTitle(range)).tag(range.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    if pageRange == .day {
                        DayPicker(day: day, today: today, zone: zone, offset: $dayOffset)
                    }
                    if data.breastfeeder == nil {
                        Button { askingBreastfeeder = true } label: {
                            (Text(ShareText.quietBreastfeeds + " · ")
                                + Text(ShareText.setBreastfeeds + " ›").fontWeight(.bold))
                                .feedText(.small)
                                .foregroundStyle(Theme.textMuted)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                    // The nights' range can reach a day before the 7 calendar days (last Friday's
                    // night on a Friday afternoon), so both must be empty (Codex's review).
                    if facts.isEmpty && nightFacts.isEmpty && (night?.items.isEmpty ?? true) {
                        Tile {
                            Text(ShareText.nothingLogged(pageRange))
                                .feedText(.body)
                                .foregroundStyle(Theme.textMuted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        let nights = NightsSection(pageRange: pageRange, who: who, facts: nightFacts, night: night, today: today,
                                                   range: nightRange, zone: zone, sides: sides) { evening in
                            dayOffset = max(0, today.days(since: evening))
                            rangeName = SharePageRange.day.rawValue
                        }
                        let bars = WhoDidWhatSection(facts: facts, range: range, rangeTitle: rangeTitle(pageRange, day, today, zone),
                                                     sides: sides)
                        if width >= 594 - 32 {
                            // Two columns on the open Duo (6A): nights left, who did what right.
                            HStack(alignment: .top, spacing: 11) {
                                nights.frame(maxWidth: .infinity)
                                bars.frame(maxWidth: .infinity)
                            }
                        } else {
                            nights
                            bars
                        }
                    }
                    if sides.right == nil {
                        Text(ShareText.notJoined)
                            .feedText(.small)
                            .foregroundStyle(Theme.textMuted)
                    }
                    if pageRange == .day {
                        Text(ShareText.swipeHint)
                            .feedText(.small)
                            .foregroundStyle(Theme.textMuted)
                            .accessibilityHidden(true)
                    }
                    SyncCheckLine(zone: zone)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .onGeometryChange(for: CGFloat.self) { $0.size.width - 32 } action: { width = $0 }
            }
            .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { drag in
                guard pageRange == .day, abs(drag.translation.width) > abs(drag.translation.height) * 1.5 else { return }
                if drag.translation.width > 60 {
                    dayOffset += 1
                } else if drag.translation.width < -60, dayOffset > 0 {
                    dayOffset -= 1
                }
            })
        }
        .foregroundStyle(Theme.text)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(ShareText.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $askingBreastfeeder) {
            BreastfeederSheet(sides: ShareSides.current()) { answer in
                breastfeederAsked = true
                askingBreastfeeder = false
                if let answer { model.store.change { $0.setBreastfeeder(answer, now: Date()) } }
            }
        }
        .onAppear {
            if model.store.data.breastfeeder == nil, !breastfeederAsked { askingBreastfeeder = true }
        }
    }

    private func rangeTitle(_ range: SharePageRange, _ day: PlainDate, _ today: PlainDate, _ zone: TimeZone) -> String {
        range == .day ? ShareText.dayName(day, today: today, in: zone) : ShareText.rangeTitle(range)
    }
}

/// "‹ Yesterday ›" (1C): back as far as there is, forward up to today.
private struct DayPicker: View {
    let day: PlainDate
    let today: PlainDate
    let zone: TimeZone
    @Binding var offset: Int

    var body: some View {
        HStack {
            Button { offset += 1 } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Day before")
            Spacer()
            Text(ShareText.dayName(day, today: today, in: zone))
                .feedText(.smallButton)
            Spacer()
            Button { offset -= 1 } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
            }
            .disabled(offset == 0)
            .accessibilityLabel("Day after")
        }
        .font(.system(size: 17, weight: .bold))
        .foregroundStyle(Theme.text)
    }
}

// MARK: - Nights

/// The nights (1A, 1B): Day shows that night's jobs in order; 7 days a bar per night (NJ4 C) and
/// three lines; 4 weeks and All the lines alone.
private struct NightsSection: View {
    let pageRange: SharePageRange
    let who: WhoDidIt
    let facts: ShareFacts
    let night: LastNight?
    let today: PlainDate
    let range: ShareRange
    let zone: TimeZone
    let sides: ShareSides
    /// Opens a night in the Day view.
    let openNight: (PlainDate) -> Void

    var body: some View {
        switch pageRange {
        case .day:
            if let night, !night.items.isEmpty {
                Tile(label: ShareText.nightTitle(night.night, slept: night.sleptSeconds, in: zone), tint: Theme.sleepTint) {
                    VStack(spacing: 0) {
                        ForEach(night.items) { item in
                            NightLine(item: item, sides: sides, zone: zone)
                        }
                    }
                }
            }
        case .week:
            Tile(label: ShareText.nightJobsTitle) {
                VStack(alignment: .leading, spacing: 12) {
                    NightBars(who: who, evenings: NightBars.evenings(who), zone: zone, sides: sides, onPick: openNight)
                    bars(alone: false)
                }
            }
        case .fourWeeks, .all:
            if ShareKind.morningLine.contains(where: { facts.total($0).count > 0 }) {
                Tile(label: pageRange == .fourWeeks ? "Nights · 4 weeks" : "Nights · all") {
                    bars(alone: true)
                }
            }
        }
    }

    private func bars(alone: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach([ShareKind.gotUpAtNight, .nightFeeds, .nightNappies], id: \.self) { kind in
                if facts.total(kind).count > 0 {
                    ShareBar(kind: kind, title: ShareText.kindTitle(kind, alone: alone), time: false, facts: facts,
                             range: range, rangeTitle: ShareText.rangeTitle(pageRange), sides: sides)
                }
            }
        }
    }
}

/// One line of a night in the Day view (1A): its time, what it was, and who.
struct NightLine: View {
    let item: ShareItem
    let sides: ShareSides
    let zone: TimeZone

    var body: some View {
        let snapshot = item.eventIDs.first.flatMap { AppModel.shared.store.data.events[$0]?.snapshot }
        let time = item.at.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone))
        let what = ShareText.what(item, snapshot: snapshot)
        let who = ShareEntriesList.person(item)
        HStack(spacing: 10) {
            Text(time)
                .feedText(.smallButton)
                .monospacedDigit()
                .frame(minWidth: 50, alignment: .leading)
            FeedMarkView(ShareBar.mark(item.kind), size: 16, relativeTo: .body)
            Text(what)
                .feedText(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
            Avatar(name: who.name, colour: who.colour, size: 22)
                .workedOutRing(who.workedOut)
        }
        .frame(minHeight: 36)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(time): \(what). \(item.kind == .gotUpAtNight ? "Got up" : "Done by") \(who.spoken)\(who.workedOut ? ", probably" : "").")
    }
}

/// One bar per night (`23-night-hours-and-night-jobs.md`, NJ1 B, NJ4 C): as tall as its jobs, the
/// busiest of the nights filling the column, split into each parent's share in their `*-mark`
/// colour with 2 pt between the parts, the household's owner at the bottom, each part's number
/// inside it when it fits, and the night's total above it; the night's short day name under it.
/// At the largest text sizes, a list of nights instead (6B).
struct NightBars: View {
    let who: WhoDidIt
    let evenings: [PlainDate]
    let zone: TimeZone
    let sides: ShareSides
    /// On the page, a tap on a night opens it in the Day view (the users' choice, 21 Nov 2026). The
    /// Graphs tile leaves it nil: a tap there opens the page.
    var onPick: ((PlainDate) -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) private var tallest: CGFloat = 112
    @ScaledMetric(relativeTo: .caption) private var width: CGFloat = 24
    /// The height a part needs for its number inside.
    @ScaledMetric(relativeTo: .caption) private var numberRoom: CGFloat = 15

    /// The 7 nights that have begun, the latest last (NJ5 B).
    static func evenings(_ who: WhoDidIt) -> [PlainDate] {
        let last = who.latestNight
        return (0..<7).map { last.adding(days: $0 - 6) }
    }

    /// One parent's part of a night, or "Other".
    struct Part: Identifiable {
        var id: String
        var name: String
        var count: Int
        var colour: Color
    }

    var body: some View {
        let jobs = Dictionary(evenings.map { ($0, who.nightJobs($0)) }, uniquingKeysWith: { first, _ in first })
        let most = max(1, jobs.values.map(\.count).max() ?? 0)
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(evenings, id: \.self) { evening in
                    let label = spoken(evening, jobs[evening] ?? [])
                    pickable(evening, label: label) {
                        Text(label)
                            .feedText(.small)
                            .frame(maxWidth: .infinity, minHeight: onPick == nil ? 0 : 44, alignment: .leading)
                    }
                }
            }
        } else {
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(evenings, id: \.self) { evening in
                    let items = jobs[evening] ?? []
                    pickable(evening, label: spoken(evening, items)) {
                        VStack(spacing: 3) {
                            Text("\(items.count)")
                                .feedText(.small)
                                .fontWeight(.bold)
                                .monospacedDigit()
                            bar(parts(items), most: most)
                            Text(ShareText.shortNight(evening, in: zone))
                                .feedText(.small)
                                .foregroundStyle(Theme.textMuted)
                                .padding(.top, 2)
                        }
                        .frame(maxWidth: .infinity, minHeight: onPick == nil ? 0 : 44, alignment: .bottom)
                    }
                }
            }
            .frame(minHeight: tallest + 40, alignment: .bottom)
        }
    }

    /// The parts bottom to top: the owner (left on the lines), the other parent, then "Other".
    @ViewBuilder
    private func bar(_ parts: [Part], most: Int) -> some View {
        let total = parts.reduce(0) { $0 + $1.count }
        if total == 0 {
            Capsule()
                .fill(Theme.track)
                .frame(width: width, height: 3)
        } else {
            // The bar's height comes from its count alone, so a night is never drawn taller than
            // a busier one (Codex's review); the 2 pt gaps come out of it, and only when the
            // smallest part still keeps 3 pt.
            let height = max(3, tallest * CGFloat(total) / CGFloat(most))
            let gaps = 2 * CGFloat(parts.count - 1)
            let smallest = CGFloat(parts.map(\.count).min() ?? 0)
            let gap: CGFloat = (height - gaps) * smallest / CGFloat(total) >= 3 ? 2 : 0
            let room = height - gap * CGFloat(parts.count - 1)
            VStack(spacing: gap) {
                ForEach(parts.reversed()) { part in
                    let height = room * CGFloat(part.count) / CGFloat(total)
                    ZStack {
                        Rectangle().fill(part.colour)
                        if height >= numberRoom {
                            Text("\(part.count)")
                                .font(.system(.caption2, design: .rounded, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(Theme.onParentMark)
                        }
                    }
                    .frame(width: width, height: height)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    /// Each parent's jobs, the owner first; anyone else as one "Other" part (2D). Parts with none
    /// are left out.
    private func parts(_ items: [ShareItem]) -> [Part] {
        let byMember = Dictionary(grouping: items, by: \.member).mapValues(\.count)
        var parts = [sides.left, sides.right].compactMap { $0 }.compactMap { member -> Part? in
            guard let count = byMember[member], count > 0 else { return nil }
            return Part(id: member.rawValue, name: sides.name(member), count: count, colour: sides.mark(member))
        }
        let others = byMember.filter { sides.isOther($0.key) }.values.reduce(0, +)
        if others > 0 { parts.append(Part(id: "other", name: "Other", count: others, colour: Theme.stone)) }
        return parts
    }

    private func spoken(_ evening: PlainDate, _ items: [ShareItem]) -> String {
        ShareText.spokenNight(evening, counts: parts(items).map { ($0.name, $0.count) }, in: zone)
    }

    /// A night as a button when the page can open it, read as one sentence either way.
    @ViewBuilder
    private func pickable(_ evening: PlainDate, label: String, @ViewBuilder content: () -> some View) -> some View {
        if let onPick {
            Button { onPick(evening) } label: {
                content().contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityHint("Shows that night")
            .accessibilityAddTraits(.isButton)
        } else {
            content()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
        }
    }
}

// MARK: - Who did what

/// One shared bar per kind (DD2, 4A), in the order of the design; a kind with nothing in the range
/// is left out.
private struct WhoDidWhatSection: View {
    let facts: ShareFacts
    let range: ShareRange
    let rangeTitle: String
    let sides: ShareSides

    var body: some View {
        let lines: [(ShareKind, Bool)] = [(.feeds, false), (.feeds, true), (.nappies, false), (.settled, false),
                                          (.medicines, false), (.baths, false), (.pumping, false)]
        let shown = lines.filter { kind, time in time ? facts.total(kind).seconds > 0 : facts.total(kind).count > 0 }
        if !shown.isEmpty {
            Tile(label: ShareText.title) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, line in
                        ShareBar(kind: line.0, title: ShareText.kindTitle(line.0, time: line.1), time: line.1, facts: facts,
                                 range: range, rangeTitle: rangeTitle, sides: sides)
                    }
                }
            }
        }
    }
}

/// A shared bar (DD2): the kind's shape and name, the household's total on the right, one bar
/// split in the parents' mark colours (16 points tall, a 2-point gap, round ends) with a grey
/// "Other" part when needed (2D), and under it each parent's number, each its own button that opens
/// the list behind it (X2, 6B). A zero is printed, and the bar is then one colour (2C). A tap on
/// the heading or the bar opens everyone's list for the line.
struct ShareBar: View {
    let kind: ShareKind
    let title: String
    let time: Bool
    let facts: ShareFacts
    let range: ShareRange
    let rangeTitle: String
    let sides: ShareSides
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let left = sides.left.map { facts.tally(kind, $0) } ?? ShareTally()
        let right = sides.right.map { facts.tally(kind, $0) } ?? ShareTally()
        let others = facts.tallies[kind, default: [:]].filter { sides.isOther($0.key) }.values
            .reduce(into: ShareTally()) { $0.count += $1.count; $0.seconds += $1.seconds }
        let total = facts.total(kind)
        let value: (ShareTally) -> Double = { time ? $0.seconds : Double($0.count) }
        VStack(alignment: .leading, spacing: 6) {
            // The heading and the bar are one button: everyone's entries for this line, each with
            // who it counted for (the users' choice B, 21 Nov 2026). The numbers under it open one
            // parent's list.
            NavigationLink {
                ShareEntriesList(request: ShareListRequest(kind: kind, member: nil, range: range, rangeTitle: rangeTitle, time: time))
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        FeedMarkView(Self.mark(kind), size: 16, relativeTo: .body)
                        Text(title).feedText(.body).fontWeight(.semibold)
                        Spacer(minLength: 4)
                        Text(ShareText.number(total, kind: kind, time: time))
                            .feedText(.body)
                            .fontWeight(.semibold)
                            .monospacedDigit()
                    }
                    SplitBar(parts: [(value(left), sides.mark(sides.left)), (value(right), sides.mark(sides.right)),
                                     (value(others), Theme.stone)])
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken(left: left, right: right, others: others, total: total))
            .accessibilityHint("Shows everyone's entries")
            .accessibilityAddTraits(.isButton)
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(spacing: 6))
            layout {
                if let member = sides.left {
                    numberLink(member: member, others: false, tally: left, dotColour: sides.mark(member), leading: true)
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
                if others.count > 0 {
                    numberLink(member: nil, others: true, tally: others, dotColour: Theme.stone, leading: true)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
                }
                if let member = sides.right {
                    numberLink(member: member, others: false, tally: right, dotColour: sides.mark(member),
                               leading: typeSize.isAccessibilitySize)
                }
            }
        }
    }

    private func numberLink(member: MemberID?, others: Bool, tally: ShareTally, dotColour: Color, leading: Bool) -> some View {
        let name = others ? "Other" : sides.name(member)
        let request = ShareListRequest(kind: kind, member: member, others: others, range: range, rangeTitle: rangeTitle, time: time)
        let words = "\(name) \(ShareText.number(tally, kind: kind, time: time))"
        return NavigationLink {
            ShareEntriesList(request: request)
        } label: {
            HStack(spacing: 5) {
                if leading { Circle().fill(dotColour).frame(width: 9, height: 9) }
                Text(words)
                    .feedText(.small)
                    .foregroundStyle(others ? Theme.textMuted : Theme.text)
                    .monospacedDigit()
                if !leading { Circle().fill(dotColour).frame(width: 9, height: 9) }
            }
            // A 44-point tap area that hangs below the words, so they sit close under the bar.
            .frame(minHeight: 44, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(words)
        .accessibilityHint("Shows these entries")
    }

    static func mark(_ kind: ShareKind) -> FeedMark {
        switch kind {
        case .feeds, .nightFeeds: .side(.left)
        case .nappies, .nightNappies: .wee
        case .settled, .gotUpAtNight, .nightSettled: .sleep
        case .medicines: .medicine
        case .baths: .bath
        case .pumping, .nightPumping: .pump
        }
    }

    private func spoken(left: ShareTally, right: ShareTally, others: ShareTally, total: ShareTally) -> String {
        var parts: [(String, String)] = []
        if let member = sides.left { parts.append((sides.name(member), ShareText.number(left, kind: kind, time: time))) }
        if let member = sides.right { parts.append((sides.name(member), ShareText.number(right, kind: kind, time: time))) }
        if others.count > 0 { parts.append(("Other", ShareText.number(others, kind: kind, time: time))) }
        return ShareText.spokenLine(title, total: ShareText.number(total, kind: kind, time: time), parts: parts)
    }
}

/// The bar itself: parts in proportion, 2 points apart, the outer ends round.
private struct SplitBar: View {
    let parts: [(Double, Color)]

    var body: some View {
        let shown = parts.filter { $0.0 > 0 }
        let sum = shown.reduce(0) { $0 + $1.0 }
        GeometryReader { proxy in
            let gaps = CGFloat(max(0, shown.count - 1)) * 2
            HStack(spacing: 2) {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, part in
                    UnevenRoundedRectangle(cornerRadii: .init(
                        topLeading: part.1 == shown.first?.1 ? 8 : 2, bottomLeading: part.1 == shown.first?.1 ? 8 : 2,
                        bottomTrailing: part.1 == shown.last?.1 ? 8 : 2, topTrailing: part.1 == shown.last?.1 ? 8 : 2))
                        .fill(part.1)
                        .frame(width: sum > 0 ? max(4, (proxy.size.width - gaps) * part.0 / sum) : 0)
                }
            }
        }
        .frame(height: 16)
        .background(sum == 0 ? Theme.track : .clear, in: Capsule())
    }
}

// MARK: - iCloud

/// A failed check, or one older than 15 minutes, at the top before the numbers, in `notice`
/// (1D). Only what this phone knows.
private struct SyncCheckBanner: View {
    let now: Date
    let zone: TimeZone

    var body: some View {
        let sync = AppModel.shared.sync
        if AppConfig.syncEnabled, sync.problem != nil || sync.householdFetchFailed
            || (sync.lastCompletedFetchAt.map { now.timeIntervalSince($0) > 15 * 60 } ?? false) {
            Text(ShareText.checkProblem(since: sync.lastCompletedFetchAt, in: zone))
                .feedText(.small)
                .foregroundStyle(Theme.text)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.notice.opacity(0.25), in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

/// "Checked with iCloud 07:38" at the bottom (1D).
private struct SyncCheckLine: View {
    let zone: TimeZone

    var body: some View {
        let sync = AppModel.shared.sync
        if AppConfig.syncEnabled {
            Text(sync.lastCompletedFetchAt.map { ShareText.checked($0, in: zone) } ?? ShareText.notCheckedYet)
                .feedText(.small)
                .foregroundStyle(Theme.textMuted)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 6)
        }
    }
}

// MARK: - "Who breastfeeds?"

/// Asked on the page the first time, once per phone (DD11, 2A); changed in Settings.
struct BreastfeederSheet: View {
    let sides: ShareSides
    /// Nil for "Not now".
    let onAnswer: (Breastfeeder?) -> Void

    var body: some View {
        // Scrolls, so nothing is cut off at the largest text sizes.
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(ShareText.breastfeederQuestion)
                    .feedText(.title)
                    .accessibilityAddTraits(.isHeader)
                Text(ShareText.breastfeederExplained)
                    .feedText(.body)
                    .foregroundStyle(Theme.textMuted)
                ForEach([sides.left, sides.right].compactMap { $0 }, id: \.self) { member in
                    Button { onAnswer(.member(member)) } label: {
                        HStack(spacing: 12) {
                            Avatar(name: sides.name(member), colour: sides.colour(member), size: 30)
                            Text(sides.name(member)).feedText(.button)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 56)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(sides.name(member))
                }
                Button { onAnswer(.nobody) } label: {
                    Text(ShareText.nobody).feedText(.button)
                        .padding(.horizontal, 14)
                        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(.plain)
                Button { onAnswer(nil) } label: {
                    Text(ShareText.notNow)
                        .feedText(.smallButton)
                        .foregroundStyle(Theme.textMuted)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(20)
        }
        .foregroundStyle(Theme.text)
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.background)
    }
}
