import FeedingCore
import FeedingInsights
import SwiftUI

// Feeds per kilo on "Bottles through the day" (Parent A, 29 Nov 2026, `docs/planning/18-feeds-per-kilo.md`,
// FP1 A, FP2 A, FP3 A, FP5, FP6 B): yesterday's bottles in ml per kilo of the last weight, large,
// then a small table of the 6 days before with the finished bottles, the notes, and the guide's own
// words for each milk under them. No line, no colour and no words about where a number sits; the
// parents compare. The AI never sees any of it.

/// One guide's words, copied word for word with its credit (FP3), from the private file
/// `Private/feed-guides.json` (FP10: never in the public repository). A build without the file
/// (CI) has no guides, and the page shows only the numbers.
struct FeedGuide: Decodable, Identifiable, Hashable {
    struct Section: Decodable, Hashable {
        let heading: String
        let paragraphs: [String]
    }

    let id: String
    let milk: MilkKind
    let publisher: String
    let pageTitle: String
    let url: String
    let copiedOn: String
    let sections: [Section]

    /// The day the words were copied; a tick must be on or after it.
    var copied: PlainDate { PlainDate(copiedOn) ?? PlainDate(year: 2026, month: 11, day: 29)! }
}

enum FeedGuides {
    /// Kept apart from the NHS passages (`NHSPassages`), so no AI card, Ask answer, NHS link or
    /// answer check can reach them (Codex review of the plan, 11).
    static let all: [FeedGuide] = {
        guard let url = Bundle.main.url(forResource: "feed-guides", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let guides = try? JSONDecoder().decode([FeedGuide].self, from: data) else { return [] }
        return guides
    }()

    static func guide(for milk: MilkKind) -> FeedGuide? { all.first { $0.milk == milk } }

    /// Ticked against its page by either parent, on or after the copy, within 90 days: the same
    /// rule and the same shared records as the NHS passages.
    static func isTicked(_ guide: FeedGuide, checks: PassageChecks, today: PlainDate) -> Bool {
        NHSPassages.isChecked(guide.id, copied: guide.copied, checks: checks, today: today)
    }

    /// How many guides wait for a tick, or a new one after 90 days: Settings counts them with the
    /// NHS passages.
    static func needingCheck(_ checks: PassageChecks, today: PlainDate) -> Int {
        all.filter { !isTicked($0, checks: checks, today: today) }.count
    }
}

/// The part under the chart (FP6 B).
struct PerKiloTile: View {
    let days: [PerKiloDay]
    let checks: PassageChecks
    let today: PlainDate
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let yesterday = days.first {
            Tile(label: PerKiloText.label) {
                VStack(alignment: .leading, spacing: 10) {
                    yesterdayPart(yesterday)
                    // A day with no bottles shows nothing (`18-feeds-per-kilo.md`, A).
                    let before = days.dropFirst().filter { $0.bottles > 0 }
                    if !before.isEmpty { table(Array(before)) }
                    guides
                }
            }
            .accessibilityIdentifier("perKilo")
        }
    }

    @ViewBuilder
    private func yesterdayPart(_ day: PerKiloDay) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let perKilo = day.perKilo {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(perKilo)").feedText(.mainTime).monospacedDigit()
                    Text("ml per kg").feedText(.subheadline).foregroundStyle(Theme.textMuted)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Yesterday, \(perKilo) millilitres per kilo")
            } else {
                Text(PerKiloText.noNumber(day)).feedText(.body).foregroundStyle(Theme.textMuted)
            }
            ForEach(PerKiloText.dayLines(day), id: \.self) { line in
                Text(line).feedText(.small).foregroundStyle(Theme.textMuted)
            }
        }
    }

    /// The 6 days before: Day, ml, Per kg, Finished. At the largest text sizes, one line each.
    @ViewBuilder
    private func table(_ rows: [PerKiloDay]) -> some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(rows) { day in
                    Text(PerKiloText.daySentence(day)).feedText(.small)
                }
            }
        } else {
            Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 5) {
                GridRow {
                    Text("Day").gridColumnAlignment(.leading)
                    Text("ml")
                    Text("Per kg")
                    Text("Finished")
                }
                .feedText(.label)
                .foregroundStyle(Theme.textMuted)
                ForEach(rows) { day in
                    GridRow {
                        Text(PerKiloText.shortDay(day.date) + (day.breastFeeds > 0 ? " *" : ""))
                            .foregroundStyle(Theme.textMuted)
                        Text(day.bottles > day.bottlesWithoutAmount ? "\(day.totalML)" : "–")
                        Text(day.perKilo.map { "\($0)" } ?? "–")
                        Text(day.withBothAmounts > 0 ? "\(day.finished) of \(day.withBothAmounts)" : "–")
                    }
                    .feedText(.small)
                    .monospacedDigit()
                }
            }
            .accessibilityRepresentation {
                VStack(alignment: .leading) {
                    ForEach(rows) { day in Text(PerKiloText.daySentence(day)) }
                }
            }
        }
        ForEach(PerKiloText.tableNotes(rows), id: \.self) { note in
            Text(note).feedText(.small).foregroundStyle(Theme.textMuted)
        }
    }

    /// The guide's words for each milk the 7 days had, within the words' ages, once ticked.
    @ViewBuilder
    private var guides: some View {
        let shown = PerKiloText.guidesToShow(days)
        let ticked = shown.filter { FeedGuides.isTicked($0, checks: checks, today: today) }
        ForEach(ticked) { guide in
            FeedGuideBox(guide: guide)
        }
        if ticked.count < shown.count {
            Text(PerKiloText.waitingForTick)
                .feedText(.small)
                .foregroundStyle(Theme.textMuted)
        }
    }
}

/// A guide's words in the NHS passage box's look (`DESIGN.md`, "NHS passage on a card"): the
/// publisher and milk as a label, the words as on the page, the credit and the link.
struct FeedGuideBox: View {
    let guide: FeedGuide

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(guide.publisher) · \(guide.milk == .formula ? "formula" : "breast milk")")
                .feedText(.label)
                .foregroundStyle(Theme.textMuted)
            ForEach(guide.sections, id: \.self) { section in
                if !section.heading.isEmpty {
                    Text(section.heading).feedText(.subheadline).bold()
                }
                ForEach(section.paragraphs, id: \.self) { paragraph in
                    Text(paragraph).feedText(.subheadline)
                }
            }
            Text("Information from \(guide.publisher), as at \(PassageDate.text(guide.copied))")
                .feedText(.small)
                .foregroundStyle(Theme.textMuted)
            if let url = URL(string: guide.url) {
                Link(destination: url) {
                    Text("Open the page ›").underline().feedText(.small).frame(minHeight: 44, alignment: .leading)
                }
                .tint(Theme.textMuted)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bottleTint, in: RoundedRectangle(cornerRadius: 12))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: 12)
                .fill(Theme.bottleMark)
                .frame(width: 4)
        }
        .accessibilityElement(children: .contain)
    }
}

/// Settings › NHS information › a guide: its words, and the tick (FP3 A), as for an NHS passage.
struct FeedGuideCheckView: View {
    let guide: FeedGuide
    private let model = AppModel.shared

    var body: some View {
        let data = model.store.data
        let today = PlainDate(Date(), in: data.householdSettings.timeZone)
        let checks = data.passageChecks
        let ticked = FeedGuides.isTicked(guide, checks: checks, today: today)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                FeedGuideBox(guide: guide)
                Tile {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Checked against the page", isOn: Binding {
                            ticked
                        } set: { on in
                            model.store.change { $0.setPassageCheck(guide.id, checkedOn: on ? today : nil, by: model.me, now: Date()) }
                        })
                        .tint(Theme.primary)
                        .accessibilityIdentifier("feedGuideTick")
                        Text(PassageCheckView.state(checks[guide.id], checked: ticked))
                            .feedText(.subheadline)
                            .foregroundStyle(Theme.textMuted)
                    }
                }
                Text("Open the page and read it beside this copy. Tick it when the words are the same.")
                    .feedText(.subheadline)
                    .foregroundStyle(Theme.textMuted)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .foregroundStyle(Theme.text)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(guide.publisher)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The words of the per-kilo part. Facts only: amounts, weights and dates; never "under", "over",
/// "enough", "too much" or "normal".
enum PerKiloText {
    static let label = "Yesterday, per kilo"
    static let breastNote = "Breastfeeds aren't measured, so they aren't in this number."
    static let waitingForTick = "The guide's words show once one of you ticks them in Settings › NHS information."

    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    private static let weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    /// "Fri 27".
    static func shortDay(_ date: PlainDate) -> String {
        // Counted from Sunday 29 Nov 2026, so 0 is a Sunday.
        let weekday = ((date.days(since: PlainDate(year: 2026, month: 11, day: 29)!) % 7) + 7) % 7
        return "\(weekdays[weekday]) \(date.day)"
    }

    /// "27 Nov".
    static func shortDate(_ date: PlainDate) -> String { "\(date.day) \(months[date.month - 1])" }

    /// "4.65 kg".
    static func kilograms(_ grams: Int) -> String {
        let kg = Double(grams) / 1000
        return kg.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "en_GB"))) + " kg"
    }

    /// When there is no number: why, in plain facts.
    static func noNumber(_ day: PerKiloDay) -> String {
        if day.bottles == 0 { return "No bottles logged yesterday." }
        if day.bottles == day.bottlesWithoutAmount { return "No bottle amounts logged yesterday." }
        return "Log a weight to see ml per kg."
    }

    /// Under the number: the milk, the weight it used, the finished bottles, and the notes.
    static func dayLines(_ day: PerKiloDay) -> [String] {
        var lines: [String] = []
        var milk: [String] = []
        if day.expressedBottles > 0 { milk.append("Expressed \(day.expressedML) ml") }
        if day.formulaBottles > 0 { milk.append("formula \(day.formulaML) ml") }
        var first = milk.joined(separator: " · ")
        if let weight = day.weight { first += (first.isEmpty ? "" : " · ") + "last weight \(kilograms(weight.grams)) on \(shortDate(weight.date))" }
        if !first.isEmpty { lines.append(first.prefix(1).uppercased() + first.dropFirst()) }
        if day.withBothAmounts > 0 { lines.append("Finished \(day.finished) of \(day.withBothAmounts) bottles") }
        if day.breastFeeds > 0 { lines.append(breastNote) }
        if day.bottlesWithoutAmount > 0 { lines.append(count(day.bottlesWithoutAmount, "bottle") + " with no amount") }
        if day.withBothAmounts > 0, day.takenWithoutMadeUp > 0 {
            lines.append(count(day.takenWithoutMadeUp, "bottle") + " with no made-up amount")
        }
        if day.unreadableFeeds > 0 {
            lines.append(count(day.unreadableFeeds, "feed") + " from a newer version of Little Log, not in this number")
        }
        return lines
    }

    /// One day of the table as a sentence, for VoiceOver and the largest text sizes.
    static func daySentence(_ day: PerKiloDay) -> String {
        guard day.bottles > 0 else { return "\(shortDay(day.date)): no bottles" }
        guard day.bottles > day.bottlesWithoutAmount else { return "\(shortDay(day.date)): no bottle amounts" }
        var parts = ["\(shortDay(day.date)): \(day.totalML) ml"]
        if let perKilo = day.perKilo { parts.append("\(perKilo) ml per kg") }
        if day.withBothAmounts > 0 { parts.append("finished \(day.finished) of \(day.withBothAmounts)") }
        if day.breastFeeds > 0 { parts.append("a breastfeed that day") }
        return parts.joined(separator: ", ")
    }

    /// Under the table.
    static func tableNotes(_ days: [PerKiloDay]) -> [String] {
        var notes: [String] = []
        if days.contains(where: { $0.breastFeeds > 0 }) { notes.append("* A breastfeed that day: " + breastNote.prefix(1).lowercased() + breastNote.dropFirst()) }
        for day in days where day.bottlesWithoutAmount > 0 {
            notes.append("\(shortDay(day.date)): " + count(day.bottlesWithoutAmount, "bottle") + " with no amount.")
        }
        return notes
    }

    /// The guides for the milks the days had, where the words' ages apply on at least one of them.
    static func guidesToShow(_ days: [PerKiloDay]) -> [FeedGuide] {
        var guides: [FeedGuide] = []
        if days.contains(where: \.breastMilkGuide), let guide = FeedGuides.guide(for: .expressed) { guides.append(guide) }
        if days.contains(where: \.formulaGuide), let guide = FeedGuides.guide(for: .formula) { guides.append(guide) }
        return guides
    }

    private static func count(_ n: Int, _ word: String) -> String { n == 1 ? "1 \(word)" : "\(n) \(word)s" }
}
