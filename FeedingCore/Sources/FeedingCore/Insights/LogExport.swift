import Foundation

// The whole log as a spreadsheet (Parent A, 28 Nov 2026, `docs/planning/17-whole-log-export.md`,
// LE1 A, LE2 A): one CSV file, one line per entry, oldest first, with the parents' notes and who
// logged and did each entry. The household's own copy: it holds only what was logged, never
// anything worked out about the baby. Photos are not in it (the journal's export has them).

/// The spreadsheet's columns, in order.
public let logExportColumns = [
    "Date", "Start", "End", "Minutes", "Kind", "Details", "Formula ml", "Expressed ml", "Left breast min",
    "Right breast min", "Pumped ml", "Weight kg", "Length cm", "Head cm", "Note", "Logged by", "Done by",
    // Added at the end, so a sheet built on the first 17 columns still lines up
    // (`18-feeds-per-kilo.md`, Codex review of the plan, 5).
    "Made up ml",
]

/// Every entry of `babyID` as CSV: a header line, then one line per entry, oldest first, by its
/// start. Deleted entries and other babies are left out; pass `visibleSnapshots`, so the copy of
/// an entry logged on both phones is left out as on every screen. Times are on `timeZone`'s clock.
/// `names` gives each parent's name; `doneBy` who did an entry, as History shows it. Lines end in
/// CRLF (RFC 4180).
public func logExportCSV(_ snapshots: [EventSnapshot], babyID: String, timeZone: TimeZone,
                         names: [MemberID: String], doneBy: (String) -> MemberID?) -> String {
    let entries = snapshots
        .filter { $0.event.deletedAt == nil && $0.event.babyID == babyID }
        .sorted { ($0.event.startedAt, $0.event.id) < ($1.event.startedAt, $1.event.id) }
    let day = LogExportClock(timeZone: timeZone, format: "yyyy-MM-dd")
    let clock = LogExportClock(timeZone: timeZone, format: "HH:mm")
    func name(_ member: MemberID?) -> String {
        guard let member else { return "" }
        return names[member] ?? ""
    }

    var lines = [logExportColumns.map { csvCell($0) }.joined(separator: ",")]
    for snapshot in entries {
        let event = snapshot.event
        let payload = snapshot.payload
        var row = LogExportRow()
        row.date = day.string(event.startedAt)
        row.start = clock.string(event.startedAt)
        if let end = event.endedAt {
            row.end = day.string(end) == row.date ? clock.string(end) : "\(day.string(end)) \(clock.string(end))"
            // An end before the start (a clock set back) gives no length rather than a false one
            // (Codex review, 4).
            if end >= event.startedAt { row.minutes = "\(Int((end.timeIntervalSince(event.startedAt) / 60).rounded()))" }
        }
        row.kind = LogExportWords.kind(event.kind)
        row.note = payload?.note ?? ""
        row.loggedBy = name(event.loggedBy)
        row.doneBy = name(doneBy(event.id))
        if payload == nil || !EventKind.known.contains(event.kind) {
            // A kind or details from a newer app version: kept as a line, and said (Codex review, 5).
            row.details = LogExportWords.unreadable
        } else {
            fillLogExportRow(&row, kind: event.kind, payload: payload, running: event.endedAt == nil)
        }
        lines.append(row.cells.enumerated().map { csvCell($1, quoted: LogExportRow.freeText.contains($0)) }.joined(separator: ","))
    }
    return lines.joined(separator: "\r\n") + "\r\n"
}

/// One line's cells, by column.
struct LogExportRow {
    var date = "", start = "", end = "", minutes = "", kind = "", details = ""
    var formula = "", expressed = "", left = "", right = "", pumped = "", weight = "", length = "", head = ""
    var note = "", loggedBy = "", doneBy = "", madeUp = ""

    /// The cells parents' own words can fill (details, note, names): always quoted.
    static let freeText: Set<Int> = [5, 14, 15, 16]

    var cells: [String] {
        [date, start, end, minutes, kind, details, formula, expressed, left, right, pumped, weight, length, head, note,
         loggedBy, doneBy, madeUp]
    }
}

/// The details and the number columns of one entry.
func fillLogExportRow(_ row: inout LogExportRow, kind: EventKind, payload: EventPayload?, running: Bool) {
    switch kind {
    case .feed:
        guard let feed = payload?.feed else { return }
        var parts: [String] = []
        if !feed.breast.isEmpty {
            parts.append(feed.breast.map { $0.side == .left ? "left" : "right" }.joined(separator: ", ").capitalizedFirstLetter)
        }
        parts += feed.bottles.map { bottle in
            let milk = bottle.milk == .formula ? "formula" : "expressed milk"
            // Taken "of" made up, when both are known (FP5); a made-up amount alone says so.
            switch (bottle.ml, bottle.madeUpML) {
            case let (taken?, madeUp?): return "\(milk) \(taken) of \(madeUp) ml"
            case let (taken?, nil): return "\(milk) \(taken) ml"
            case let (nil, madeUp?): return "\(milk), \(madeUp) ml made up"
            case (nil, nil): return milk
            }
        }
        row.details = parts.joined(separator: "; ").capitalizedFirstLetter
        // A milk's total once any of its bottles has an amount, 0 included: a bottle left whole is
        // a measured 0, not a blank (Codex review of the plan, 5).
        func total(_ amounts: [Int?]) -> String {
            let known = amounts.compactMap { $0 }
            return known.isEmpty ? "" : "\(known.reduce(0, +))"
        }
        row.formula = total(feed.bottles.filter { $0.milk == .formula }.map(\.ml))
        row.expressed = total(feed.bottles.filter { $0.milk == .expressed }.map(\.ml))
        row.madeUp = total(feed.bottles.map(\.madeUpML))
        // A side's minutes when any of its times was logged, 0 included (Codex review, 3).
        func minutes(_ side: BreastSide) -> String {
            let timed = feed.breast.filter { $0.side == side }.compactMap(\.durationSeconds)
            return timed.isEmpty ? "" : "\(Int((Double(timed.reduce(0) { $0 + max(0, $1) }) / 60).rounded()))"
        }
        row.left = minutes(.left)
        row.right = minutes(.right)
        if running { row.details = ([row.details, "still running"].filter { !$0.isEmpty }).joined(separator: "; ").capitalizedFirstLetter }
    case .pump:
        guard let pump = payload?.pump else { return }
        var parts: [String] = []
        if pump.side != .right { parts.append("left" + (pump.leftML.map { " \($0) ml" } ?? "")) }
        if pump.side != .left { parts.append("right" + (pump.rightML.map { " \($0) ml" } ?? "")) }
        if running { parts.append("still running") }
        row.details = parts.joined(separator: ", ").capitalizedFirstLetter
        row.pumped = pump.totalML > 0 ? "\(pump.totalML)" : ""
    case .sleep:
        row.details = running ? "Still asleep" : ""
    case .nappy:
        guard let nappy = payload?.nappy else { return }
        var parts = [nappy.wee && nappy.poo ? "wee and poo" : nappy.wee ? "wee" : nappy.poo ? "poo" : "dry"]
        if nappy.poo {
            if let colour = nappy.colour { parts.append(colour.rawValue) }
            if let consistency = nappy.consistency { parts.append(consistency.rawValue) }
        }
        row.details = parts.joined(separator: ", ").capitalizedFirstLetter
    case .growth:
        guard let growth = payload?.growth else { return }
        // From the stored whole grams and millimetres, so nothing is lost (Codex review, 3).
        row.weight = growth.weightGrams.map { fixedPoint($0, places: 3) } ?? ""
        row.length = growth.lengthMM.map { fixedPoint($0, places: 1) } ?? ""
        row.head = growth.headMM.map { fixedPoint($0, places: 1) } ?? ""
    case .medicine:
        guard let medicine = payload?.medicine else { return }
        let amount = medicine.amount.flatMap { $0.isEmpty ? nil : $0 }
        row.details = [medicine.name, amount].compactMap { $0 }.joined(separator: ", ")
    case .milestone:
        row.details = payload?.milestone?.title ?? ""
    default:
        break
    }
}

/// The words the file uses for each kind.
enum LogExportWords {
    static let unreadable = "Details from a newer app version"

    static func kind(_ kind: EventKind) -> String {
        switch kind {
        case .feed: "Feed"
        case .pump: "Pumping"
        case .sleep: "Sleep"
        case .nappy: "Nappy"
        case .growth: "Growth"
        case .medicine: "Medicine"
        case .milestone: "First"
        case .bath: "Bath"
        default: kind.rawValue
        }
    }
}

/// The first characters a spreadsheet may take as the start of a formula: =, +, -, @, their
/// full-width forms, and a tab or line break before them (Codex review, 2).
let formulaStarts: Set<Unicode.Scalar> = ["=", "+", "-", "@", "\u{FF1D}", "\u{FF0B}", "\u{FF0D}", "\u{FF20}",
                                          "\t", "\r", "\n"]

/// One cell. A cell that would start like a formula starts with an apostrophe, so a spreadsheet
/// opening it shows it as words. Quoted when it holds a comma, a semicolon, a quote or a line
/// break (RFC 4180), checked by Unicode scalar, as "\r\n" is one Swift character (Codex review, 1),
/// and always with `quoted` (the free-text cells).
func csvCell(_ value: String, quoted: Bool = false) -> String {
    var text = value
    if let first = text.unicodeScalars.first, formulaStarts.contains(first) { text = "'" + text }
    let special = text.unicodeScalars.contains { $0 == "," || $0 == ";" || $0 == "\"" || $0 == "\n" || $0 == "\r" }
    guard quoted || special else { return text }
    return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
}

/// "3.981" from 3981 and 3 places, "54.0" from 540 and 1: whole stored units with a point,
/// whatever the phone's region, with no rounding.
func fixedPoint(_ value: Int, places: Int) -> String {
    var scale = 1
    for _ in 0..<places { scale *= 10 }
    let whole = abs(value) / scale, part = abs(value) % scale
    let digits = String(part)
    return (value < 0 ? "-" : "") + "\(whole)." + String(repeating: "0", count: places - digits.count) + digits
}

/// A fixed date or time format on the household's clock, the same in every region.
struct LogExportClock {
    let formatter: DateFormatter

    init(timeZone: TimeZone, format: String) {
        formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = format
    }

    func string(_ date: Date) -> String { formatter.string(from: date) }
}

extension String {
    /// "Left, right" from "left, right".
    var capitalizedFirstLetter: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}
