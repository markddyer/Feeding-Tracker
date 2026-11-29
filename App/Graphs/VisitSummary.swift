import FeedingCore
import SwiftUI

// "For the health visitor" (Parent A, 28 Nov 2026, `docs/planning/16-health-visitor-summary.md`,
// look C): averages for feeds, nappies and sleep, then the day-by-day table, then weights and
// medicines, over 7 days, 14 days or from a date; whole days only, ending yesterday. The share button
// makes the same as an A4 PDF (`VisitSummaryPaper.swift`). Facts only: never "normal", a target, a
// verdict, red or green, a medicine amount or a dose.

/// How far back the summary goes (HV2). Each phone remembers its choice.
enum VisitRange: String, CaseIterable {
    case week, fortnight, fromDate
}

/// The summary's page, opened from its tile on the Graphs tab.
struct VisitSummaryRequest: Hashable {}

/// The tile on the Graphs tab, under "Who did what" (HV4). A tap anywhere, or on its ›, opens it.
struct VisitSummaryTile: View {
    let open: () -> Void

    var body: some View {
        Tile(label: VisitText.title, accessory: AnyView(
            Button(action: open) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.textMuted)
                    .frame(minWidth: 28, minHeight: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(VisitText.title)
            .accessibilityHint(VisitText.tileHint)
            .accessibilityIdentifier("visitTileOpen"))) {
            Text(VisitText.tileLine)
                .feedText(.subheadline)
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
    }
}

/// The summary itself: the switch, the averages, the table, weight and medicines, and the share
/// button for the PDF. Two columns on the open Duo.
struct VisitSummaryPage: View {
    private let model = AppModel.shared
    @AppStorage("visit.range") private var rangeName = VisitRange.week.rawValue
    /// The first day for "From a date", as "2026-11-01".
    @AppStorage("visit.from") private var fromText = ""
    @State private var width: CGFloat = 0

    var body: some View {
        // On each minute's turn, so the span moves on at midnight itself (Codex review, 10).
        TimelineView(.everyMinute) { _ in
            let now = Date()
            let data = model.store.data
            let zone = data.householdSettings.timeZone
            let babyID = model.baby?.name ?? ""
            let visible = data.visibleSnapshots(babyID: babyID)
            let today = PlainDate(now, in: zone)
            let first = visitFirstDay(visible, babyID: babyID, timeZone: zone, now: now)
            let range = VisitRange(rawValue: rangeName) ?? .week
            let from = VisitText.from(range, picked: PlainDate(fromText), today: today, first: first)
            let summary = visitSummary(visible, babyID: babyID, timeZone: zone, dayHours: data.householdSettings.dayHours,
                                       from: from, to: today.adding(days: -1), now: now)
            let details = model.babyDetails
            let about = VisitAbout(name: details?.name ?? "", birthDate: details?.birthDate, zone: zone, made: now)
            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    Text(VisitText.title)
                        .feedText(.title)
                        .accessibilityAddTraits(.isHeader)
                    if let summary {
                        Text(VisitText.subtitle(summary, about: about, today: today))
                            .feedText(.small)
                            .foregroundStyle(Theme.textMuted)
                            .accessibilityIdentifier("visitSpan")
                    }
                    Picker("Days shown", selection: $rangeName) {
                        Text("7 days").tag(VisitRange.week.rawValue)
                        Text("14 days").tag(VisitRange.fortnight.rawValue)
                        Text("From a date").tag(VisitRange.fromDate.rawValue)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("visitRange")
                    if range == .fromDate, let first, first < today {
                        // From the first moment of the first day logged to the last of yesterday.
                        DatePicker("First day", selection: fromBinding(first: first, today: today, zone: zone),
                                   in: first.firstMoment(in: zone)...today.firstMoment(in: zone).addingTimeInterval(-1),
                                   displayedComponents: .date)
                            .environment(\.timeZone, zone)
                            .feedText(.body)
                            .accessibilityIdentifier("visitFirstDay")
                    }
                    if let summary {
                        let left = VStack(alignment: .leading, spacing: 11) { VisitAverages(summary: summary, zone: zone) }
                        let right = VStack(alignment: .leading, spacing: 11) {
                            VisitDayTable(summary: summary, zone: zone)
                            VisitGrowthTile(summary: summary, zone: zone)
                            VisitMedicinesTile(summary: summary)
                        }
                        if width >= 594 - 32 {
                            HStack(alignment: .top, spacing: 11) {
                                left.frame(maxWidth: .infinity, alignment: .topLeading)
                                right.frame(maxWidth: .infinity, alignment: .topLeading)
                            }
                        } else {
                            left
                            right
                        }
                        Text(VisitText.footnote)
                            .feedText(.small)
                            .foregroundStyle(Theme.textMuted)
                    } else {
                        Tile {
                            Text(VisitText.nothingYet)
                                .feedText(.body)
                                .foregroundStyle(Theme.textMuted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .onGeometryChange(for: CGFloat.self) { $0.size.width - 32 } action: { width = $0 }
            }
            .toolbar {
                if let summary {
                    ToolbarItem(placement: .topBarTrailing) {
                        let paper = VisitSummaryPDF(summary: summary, about: about)
                        ShareLink(item: paper, preview: SharePreview(paper.fileName)) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel(VisitText.shareLabel)
                        .accessibilityIdentifier("visitShare")
                    }
                }
            }
        }
        .foregroundStyle(Theme.text)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(VisitText.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
    }

    /// The date picker's day, kept as text so the phone remembers it. Read live from what is kept,
    /// and kept between the first day logged and yesterday both ways (Codex review, 9).
    private func fromBinding(first: PlainDate, today: PlainDate, zone: TimeZone) -> Binding<Date> {
        let fromText = $fromText
        return Binding(
            get: { GraphText.midday(VisitText.from(.fromDate, picked: PlainDate(fromText.wrappedValue), today: today, first: first), in: zone) },
            set: { fromText.wrappedValue = VisitText.from(.fromDate, picked: PlainDate($0, in: zone), today: today, first: first).description })
    }
}

/// Who and when, for the subtitle and the paper's top.
struct VisitAbout: Hashable, Sendable {
    var name: String
    var birthDate: PlainDate?
    var zone: TimeZone
    /// When the summary was made: "Made Sat 28 Nov 2026, 15:20" on paper.
    var made: Date
}

/// Feeds, pumping, nappies and sleep as a day on average, each with its lowest and highest day.
/// A part with nothing logged in the span is left out.
struct VisitAverages: View {
    let summary: VisitSummary
    let zone: TimeZone

    var body: some View {
        ForEach(VisitText.blocks(summary, zone: zone)) { block in
            VisitBlock(block: block)
        }
    }
}

/// One block of averages: its shape and label, then a line per fact.
struct VisitBlock: View {
    let block: VisitText.Block
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                FeedMarkView(block.mark, size: 12, relativeTo: .caption2)
                Text(block.title).feedText(.label).foregroundStyle(Theme.textMuted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(block.lines) { line in
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 1))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                layout {
                    Text(line.label).feedText(.subheadline)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
                    VisitValue(line: line)
                        .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                }
                // Read as one line: "Feeds a day, 8.1 (7 to 9)".
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Radius.tile))
        .accessibilityIdentifier("visitBlock-\(block.id)")
    }
}

/// A fact's value: the number in bold, then its muted note ("(6 to 8)", "on Wed 25"), and the poo
/// colours each with its swatch.
struct VisitValue: View {
    let line: VisitText.Line
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if line.colours.isEmpty {
            (Text(line.value).fontWeight(.bold) + Text(line.note.map { " " + $0 } ?? "").foregroundStyle(Theme.textMuted))
                .feedText(.subheadline)
                .monospacedDigit()
        } else {
            // One under another at the largest text sizes, so all five colours fit (Codex review, 13).
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                ForEach(line.colours) { count in
                    HStack(spacing: 4) {
                        Circle().fill(VisitText.swatch(count.colour)).frame(width: 9, height: 9)
                            .overlay(Circle().stroke(Theme.textMuted, lineWidth: count.colour == .pale ? 1 : 0))
                        Text("\(CareText.colourName(count.colour)) \(count.count)").fontWeight(.bold)
                    }
                }
            }
            .feedText(.subheadline)
            .monospacedDigit()
        }
    }
}

/// Day by day, newest first, then "A day". A column with nothing in the whole span is left out.
/// At the accessibility text sizes each day is a short list instead.
struct VisitDayTable: View {
    let summary: VisitSummary
    let zone: TimeZone
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let columns = VisitText.columns(summary)
        VStack(alignment: .leading, spacing: 7) {
            Text(VisitText.dayByDay).feedText(.label).foregroundStyle(Theme.textMuted).accessibilityAddTraits(.isHeader)
            if typeSize.isAccessibilitySize {
                ForEach(summary.days.reversed()) { day in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(VisitText.dayName(day.date, zone: zone)).feedText(.subheadline).fontWeight(.bold)
                        Text(VisitText.daySentence(day, columns: columns)).feedText(.subheadline)
                    }
                    .accessibilityElement(children: .combine)
                }
                // The averages too (Codex review, 13).
                VStack(alignment: .leading, spacing: 2) {
                    Text(VisitText.aDayOnAverage).feedText(.subheadline).fontWeight(.bold)
                    Text(VisitText.averageSentence(summary, columns: columns)).feedText(.subheadline)
                }
                .accessibilityElement(children: .combine)
            } else {
                Grid(alignment: .trailing, horizontalSpacing: 6, verticalSpacing: 5) {
                    GridRow {
                        Text(VisitText.dayHeading).gridColumnAlignment(.leading)
                        ForEach(columns) { Text($0.heading).multilineTextAlignment(.trailing) }
                    }
                    .feedText(.small)
                    .foregroundStyle(Theme.textMuted)
                    ForEach(summary.days.reversed()) { day in
                        Divider().gridCellUnsizedAxes(.horizontal).overlay(Theme.track)
                        GridRow {
                            Text(VisitText.shortDay(day.date, zone: zone)).foregroundStyle(Theme.textMuted).gridColumnAlignment(.leading)
                            ForEach(columns) { Text($0.value(day)) }
                        }
                    }
                    Divider().gridCellUnsizedAxes(.horizontal).overlay(Theme.textMuted)
                    GridRow {
                        Text(VisitText.aDay).gridColumnAlignment(.leading)
                        ForEach(columns) { Text($0.average(summary)) }
                    }
                    .fontWeight(.heavy)
                }
                .feedText(.subheadline)
                .monospacedDigit()
                // VoiceOver reads a sentence a day, then the averages, not cell by cell (a modifier
                // on a grid row would be copied onto each of its cells).
                .accessibilityRepresentation {
                    VStack(alignment: .leading) {
                        ForEach(summary.days.reversed()) { day in
                            Text("\(VisitText.dayName(day.date, zone: zone)): \(VisitText.daySentence(day, columns: columns))")
                        }
                        Text("\(VisitText.aDayOnAverage): \(VisitText.averageSentence(summary, columns: columns))")
                    }
                    .accessibilityIdentifier("visitTable")
                }
                .accessibilityIdentifier("visitTable")
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Radius.tile))
    }
}

/// The growth entries in the span, newest first, with the weight change under them; or the last
/// weight before the span.
struct VisitGrowthTile: View {
    let summary: VisitSummary
    let zone: TimeZone

    var body: some View {
        if !summary.growth.isEmpty || summary.lastWeightBefore != nil {
            VisitBlock(block: VisitText.growthBlock(summary, zone: zone))
        }
    }
}

/// The medicines logged in the span, by name: how many times and on how many days.
struct VisitMedicinesTile: View {
    let summary: VisitSummary

    var body: some View {
        if !summary.medicines.isEmpty {
            VisitBlock(block: VisitText.medicinesBlock(summary))
        }
    }
}

/// The words of "For the health visitor". Facts only: counts, amounts and lengths; never "normal",
/// "enough", "too", "good", "low", a target, a medicine amount or a dose.
enum VisitText {
    static let title = "For the health visitor"
    static let tileLine = "Feeds, nappies, sleep and weight on one page, to show at a visit or share as a PDF."
    static let tileHint = "Opens the summary"
    static let shareLabel = "Share as a PDF"
    static let nothingYet = "Nothing logged before today yet."
    static let footnote = "Days run midnight to midnight. Today is left out, as it hasn't ended."
    static let dayByDay = "Day by day"
    static let dayHeading = "Day"
    static let aDay = "A day"
    static let aDayOnAverage = "A day on average"

    /// The span's first day: 7 or 14 whole days back from yesterday, or the day picked (the first
    /// day logged when none was picked, or one before it).
    static func from(_ range: VisitRange, picked: PlainDate?, today: PlainDate, first: PlainDate?) -> PlainDate {
        switch range {
        case .week: return today.adding(days: -7)
        case .fortnight: return today.adding(days: -14)
        case .fromDate:
            let earliest = first ?? today.adding(days: -7)
            guard let picked else { return max(earliest, today.adding(days: -7)) }
            return min(max(picked, earliest), today.adding(days: -1))
        }
    }

    // MARK: Numbers

    /// "7.3", or "7" for a whole number.
    static func count(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
    }

    /// To the nearest whole ml, as the table's days are, so the split and the total agree as closely
    /// as whole numbers can (Codex review, 8).
    static func ml(_ value: Double) -> Int { Int(value.rounded()) }

    /// "15.5h", for sleep in a narrow column.
    static func hours(_ seconds: TimeInterval) -> String { String(format: "%.1fh", seconds / 3600) }

    /// "42 min".
    static func minutes(_ seconds: Double) -> String { "\(Int((seconds / 60).rounded())) min" }

    // MARK: Days

    /// "Sat 21 Nov 2026", put together by hand so no comma creeps in ("Sat, 21 Nov 2026"), with the
    /// weekday, month and year only when asked for.
    static func dayWords(_ day: PlainDate, zone: TimeZone, weekday: Bool = true, month: Bool = true, year: Bool = false) -> String {
        let noon = GraphText.midday(day, in: zone)
        var parts: [String] = []
        if weekday { parts.append(noon.formatted(Date.FormatStyle(timeZone: zone).weekday(.abbreviated))) }
        parts.append("\(day.day)")
        if month { parts.append(noon.formatted(Date.FormatStyle(timeZone: zone).month(.abbreviated))) }
        if year { parts.append("\(day.year)") }
        return parts.joined(separator: " ")
    }

    /// "Sat 21", for the table.
    static func shortDay(_ day: PlainDate, zone: TimeZone) -> String {
        dayWords(day, zone: zone, month: false)
    }

    /// "Saturday 21 November", for VoiceOver.
    static func dayName(_ day: PlainDate, zone: TimeZone) -> String {
        GraphText.midday(day, in: zone).formatted(Date.FormatStyle(timeZone: zone).weekday(.wide).day().month(.wide))
    }

    /// "Sat 21 to Fri 27 Nov", "Sat 31 Oct to Fri 6 Nov", with the years when they differ from
    /// `year`'s, or always with `withYear`.
    static func span(_ from: PlainDate, _ to: PlainDate, zone: TimeZone, withYear: Bool) -> String {
        func words(_ day: PlainDate, month: Bool, year: Bool) -> String {
            dayWords(day, zone: zone, month: month, year: year)
        }
        let years = withYear || from.year != to.year
        if from == to { return words(to, month: true, year: withYear) }
        let sameMonth = from.month == to.month && from.year == to.year
        return "\(words(from, month: !sameMonth, year: years && from.year != to.year)) to \(words(to, month: true, year: years))"
    }

    /// "7 days", "1 day".
    static func dayCount(_ summary: VisitSummary) -> String {
        GraphText.count(summary.dayCount, "day", "days")
    }

    /// "Baby · 5 weeks old · Sat 21 to Fri 27 Nov · 7 days". With no name or birth date, those parts
    /// are left out.
    static func subtitle(_ summary: VisitSummary, about: VisitAbout, today: PlainDate) -> String {
        ([about.name.isEmpty ? nil : about.name, age(about, on: today),
          span(summary.from, summary.to, zone: about.zone, withYear: false), dayCount(summary)] as [String?])
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// "5 weeks old", or nil with no birth date.
    static func age(_ about: VisitAbout, on day: PlainDate) -> String? {
        guard let birth = about.birthDate, let age = BabyAge(on: day, birthDate: birth) else { return nil }
        if case .dayOfBirth = age { return age.words }
        return "\(age.words) old"
    }

    // MARK: Blocks

    struct Line: Identifiable {
        let label: String
        var value = ""
        var note: String?
        var colours: [PooColourCount] = []
        /// The label, unless two lines can share it (two weights on one day: their event IDs).
        var key: String?
        var id: String { key ?? label }

        /// What VoiceOver reads after the label.
        var spoken: String {
            if !colours.isEmpty { return colours.map { "\(CareText.colourName($0.colour)) \($0.count)" }.joined(separator: ", ") }
            return [value, note?.trimmingCharacters(in: CharacterSet(charactersIn: "()"))].compactMap { $0 }.joined(separator: ", ")
        }
    }

    struct Block: Identifiable {
        let id: String
        let title: String
        let mark: FeedMark
        let lines: [Line]
    }

    /// "(6 to 8)", "(270 to 570 ml)"; nil when every day was the same ("7 (7 to 7)" says nothing).
    static func range(_ lowest: String, _ highest: String) -> String? {
        let low = lowest.split(separator: " ").first, high = highest.split(separator: " ").first
        return low == high ? nil : "(\(lowest) to \(highest))"
    }

    static func blocks(_ summary: VisitSummary, zone: TimeZone) -> [Block] {
        var blocks: [Block] = []
        if summary.hasFeeds || summary.hasBottles {
            var lines: [Line] = []
            if let feeds = summary.stat({ Double($0.feeds) }) {
                lines.append(Line(label: "Feeds a day", value: count(feeds.average),
                                  note: range(count(feeds.lowest), count(feeds.highest))))
            }
            if summary.hasBreast, let breast = summary.stat({ Double($0.breastFeeds) }),
               let seconds = summary.stat({ Double($0.breastSeconds) }) {
                lines.append(Line(label: "Breastfeeds a day", value: count(breast.average),
                                  note: "· \(minutes(seconds.average)) a day"))
            }
            if summary.hasBottles, let bottles = summary.stat({ Double($0.bottleML) }) {
                lines.append(Line(label: "Bottles a day", value: "\(ml(bottles.average)) ml",
                                  note: range("\(ml(bottles.lowest))", "\(ml(bottles.highest)) ml")))
                if summary.hasBothMilks, let formula = summary.stat({ Double($0.formulaML) }),
                   let expressed = summary.stat({ Double($0.expressedML) }) {
                    lines.append(Line(label: "Formula · Expressed", value: "\(ml(formula.average)) ml · \(ml(expressed.average)) ml"))
                }
            }
            if let gaps = summary.longestGaps {
                lines.append(Line(label: "Longest time between feeds", value: GraphText.elapsed(gaps.average), note: "on average"))
            }
            blocks.append(Block(id: "feeds", title: "Feeds", mark: .bottle, lines: lines))
        }
        if summary.hasPumping, let pumped = summary.stat({ Double($0.pumpedML) }),
           let sessions = summary.stat({ Double($0.pumpSessions) }) {
            blocks.append(Block(id: "pumping", title: "Pumping", mark: .pump, lines: [
                Line(label: "Pumped a day", value: "\(ml(pumped.average)) ml", note: range("\(ml(pumped.lowest))", "\(ml(pumped.highest)) ml")),
                Line(label: "Sessions a day", value: count(sessions.average)),
            ]))
        }
        if summary.hasNappies, let wet = summary.stat({ Double($0.wet) }), let dirty = summary.stat({ Double($0.dirty) }) {
            var lines = [Line(label: "Wet a day", value: count(wet.average), note: range(count(wet.lowest), count(wet.highest))),
                         Line(label: "Dirty a day", value: count(dirty.average), note: range(count(dirty.lowest), count(dirty.highest)))]
            if !summary.pooColours.isEmpty { lines.append(Line(label: "Poo colours", colours: summary.pooColours)) }
            blocks.append(Block(id: "nappies", title: "Nappies", mark: .weeAndPoo, lines: lines))
        }
        if summary.hasSleep, let asleep = summary.stat({ $0.sleepSeconds }) {
            var lines = [Line(label: "Asleep a day", value: hours(asleep.average), note: range(hours(asleep.lowest), hours(asleep.highest)))]
            if let longest = summary.longestSleep {
                lines.append(Line(label: "Longest sleep", value: GraphText.elapsed(longest.seconds),
                                  note: "on \(shortDay(longest.day, zone: zone))"))
            }
            blocks.append(Block(id: "sleep", title: "Sleep", mark: .sleep, lines: lines))
        }
        return blocks
    }

    static func growthBlock(_ summary: VisitSummary, zone: TimeZone) -> Block {
        var lines = summary.growth.reversed().map { entry in
            Line(label: GraphText.shortDate(entry.at, in: zone), value: CareText.growthLine(entry.growth), key: entry.id)
        }
        if let change = summary.weightChange {
            lines.append(Line(label: "Change", value: GraphText.weightChange(change.grams, since: change.since, in: zone)))
        }
        // With no weight in the span (a length alone, say), the last weight before it (Codex review, 12).
        if let last = summary.lastWeightBefore {
            lines.append(Line(label: "Last weight logged", value: CareText.weight(last.grams),
                              note: "on \(GraphText.shortDate(last.at, in: zone))"))
        }
        return Block(id: "growth", title: "Weight", mark: .growth, lines: lines)
    }

    static func medicinesBlock(_ summary: VisitSummary) -> Block {
        Block(id: "medicines", title: "Medicines", mark: .medicine, lines: summary.medicines.map { medicine in
            Line(label: medicine.name, value: GraphText.count(medicine.times, "time", "times"),
                 note: "· on \(GraphText.count(medicine.days, "day", "days"))")
        })
    }

    static func swatch(_ colour: PooColour) -> Color {
        switch colour {
        case .brown: Theme.pooBrown
        case .yellow: Theme.pooYellow
        case .green: Theme.pooGreen
        case .pale: Theme.pooPale
        default: Theme.textMuted
        }
    }

    // MARK: The table

    struct Column: Identifiable {
        let id: String
        let heading: String
        /// VoiceOver's words: "6 feeds".
        let spoken: (VisitDay) -> String
        let value: (VisitDay) -> String
        let average: (VisitSummary) -> String
    }

    /// The table's columns, each only when it has something in the span.
    static func columns(_ summary: VisitSummary) -> [Column] {
        func avg(_ value: @escaping (VisitDay) -> Double, _ format: @escaping (Double) -> String) -> (VisitSummary) -> String {
            { summary in summary.stat(value).map { format($0.average) } ?? "" }
        }
        var columns: [Column] = []
        if summary.hasFeeds {
            columns.append(Column(id: "feeds", heading: "Feeds", spoken: { GraphText.count($0.feeds, "feed", "feeds") },
                                  value: { "\($0.feeds)" }, average: avg({ Double($0.feeds) }, count)))
        }
        if summary.hasBottles {
            columns.append(Column(id: "bottles", heading: "Bottles\nml", spoken: { "\($0.bottleML) ml from bottles" },
                                  value: { "\($0.bottleML)" }, average: avg({ Double($0.bottleML) }, { "\(ml($0))" })))
        }
        if summary.hasBreast {
            columns.append(Column(id: "breast", heading: "Breast\nmin", spoken: { "\(minutes(Double($0.breastSeconds))) at the breast" },
                                  value: { "\(Int((Double($0.breastSeconds) / 60).rounded()))" },
                                  average: avg({ Double($0.breastSeconds) }, { "\(Int(($0 / 60).rounded()))" })))
        }
        // Each nappy column only with something in it (Codex review, 13).
        if summary.hasWet {
            columns.append(Column(id: "wet", heading: "Wet", spoken: { "\($0.wet) wet" }, value: { "\($0.wet)" },
                                  average: avg({ Double($0.wet) }, count)))
        }
        if summary.hasDirty {
            columns.append(Column(id: "dirty", heading: "Dirty", spoken: { "\($0.dirty) dirty" }, value: { "\($0.dirty)" },
                                  average: avg({ Double($0.dirty) }, count)))
        }
        if summary.hasSleep {
            columns.append(Column(id: "asleep", heading: "Asleep", spoken: { "\(hours($0.sleepSeconds)) asleep" },
                                  value: { hours($0.sleepSeconds) }, average: avg({ $0.sleepSeconds }, hours)))
        }
        return columns
    }

    /// One day as a sentence, for VoiceOver and the largest text sizes: "6 feeds, 330 ml from
    /// bottles, 7 wet, 3 dirty, 14.3h asleep".
    static func daySentence(_ day: VisitDay, columns: [Column]) -> String {
        columns.map { $0.spoken(day) }.joined(separator: ", ")
    }

    static func averageSentence(_ summary: VisitSummary, columns: [Column]) -> String {
        columns.map { "\($0.heading.replacingOccurrences(of: "\n", with: " ")) \($0.average(summary))" }.joined(separator: ", ")
    }

    // MARK: The paper

    /// "Baby, 21 to 27 Nov 2026.pdf".
    static func fileName(_ summary: VisitSummary, about: VisitAbout) -> String {
        let name = about.name.isEmpty ? "Little Log" : about.name
        let to = dayWords(summary.to, zone: about.zone, weekday: false, year: true)
        let from = dayWords(summary.from, zone: about.zone, weekday: false,
                            month: summary.from.month != summary.to.month || summary.from.year != summary.to.year,
                            year: summary.from.year != summary.to.year)
        return HouseholdData.safeName("\(name), \(from) to \(to)") + ".pdf"
    }
}
