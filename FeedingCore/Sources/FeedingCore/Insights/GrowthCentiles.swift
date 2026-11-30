import Foundation

// The growth chart's lines (Parent A, 29 Nov 2026, `docs/planning/18-feeds-per-kilo.md`, FP1 C,
// FP4 A, FP7 A, and Codex's review of the plan, 12 to 14): the UK-WHO chart's 9 weight lines, from
// the WHO Child Growth Standards' L, M and S values by day, drawn behind the baby's weights from 2
// weeks old. The data is never in this repository (FP10): the app reads it from a private file and
// hands it in. Lines only: nothing here says where a weight sits.

/// Which chart: the WHO's girls' or boys' standards, or no lines.
public enum GrowthChart: String, Hashable, Sendable, Codable, CaseIterable {
    case girls
    case boys
    /// No lines, as for a baby born before 37 weeks until corrected age is built (Codex review, 14).
    case off
}

/// One day's L, M and S.
public struct LMS: Hashable, Sendable {
    public var l: Double
    public var m: Double
    public var s: Double

    public init(l: Double, m: Double, s: Double) {
        self.l = l
        self.m = m
        self.s = s
    }

    /// The value at `z`: M·(1 + L·S·z)^(1/L), or M·exp(S·z) when L is 0. Nil where the formula has no
    /// value (1 + L·S·z at or below 0, far outside the 9 lines).
    public func value(atZ z: Double) -> Double? {
        guard m > 0, s > 0 else { return nil }
        if abs(l) < 1e-9 { return m * exp(s * z) }
        let base = 1 + l * s * z
        guard base > 0 else { return nil }
        return m * pow(base, 1 / l)
    }
}

/// The UK-WHO chart's 9 lines, by their own z-scores (the RCPCH's nine-centile format), not values
/// worked back from their names (Codex review, 12).
public struct CentileLine: Hashable, Sendable, Identifiable {
    public var name: String
    public var z: Double
    public var id: String { name }

    public static let nine: [CentileLine] = [
        CentileLine(name: "0.4th", z: -2.67), CentileLine(name: "2nd", z: -2), CentileLine(name: "9th", z: -1.33),
        CentileLine(name: "25th", z: -0.67), CentileLine(name: "50th", z: 0), CentileLine(name: "75th", z: 0.67),
        CentileLine(name: "91st", z: 1.33), CentileLine(name: "98th", z: 2), CentileLine(name: "99.6th", z: 2.67),
    ]

    /// The lines the charts draw: every other one of the nine (Parent A, 30 Nov 2026: nine were too
    /// busy; "four or five at the most sensible intervals"). Evenly spaced, each gap two of the red
    /// book's centile spaces, and the outer two still the chart's edges.
    public static let shown: [CentileLine] = stride(from: 0, to: nine.count, by: 2).map { nine[$0] }
}

/// Where a weight sits against the nine lines, the red book's way (Parent A's choice A, 30 Nov
/// 2026, `18-feeds-per-kilo.md` FP11): on a line when close to it, otherwise between two, or past
/// the outer ones. A position only: never "low", "high", "normal" or a colour.
public enum CentilePosition: Hashable, Sendable {
    case on(CentileLine)
    case between(CentileLine, CentileLine)
    case below(CentileLine)
    case above(CentileLine)

    /// Within a quarter of a centile space (two thirds of a standard deviation) counts as on a line.
    public static let onLine = 0.67 / 4
}

/// The WHO weight-for-age values for one chart, by age in days from 0.
public struct WeightForAge: Sendable {
    public var chart: GrowthChart
    /// Index = age in days.
    public var days: [LMS]

    /// The lines start at 2 weeks, as on the UK-WHO chart, whose first 2 weeks use other data.
    public static let firstDay = 14

    /// The last day the data covers.
    public var lastDay: Int { days.count - 1 }

    public func lms(day: Int) -> LMS? { days.indices.contains(day) ? days[day] : nil }

    /// The z-score of `kilograms` at `day`, from 2 weeks to the data's last day: the inverse of the
    /// LMS formula, ((kg / M)^L − 1) / (L·S), or ln(kg / M) / S when L is 0.
    public func z(kilograms kg: Double, day: Int) -> Double? {
        guard day >= Self.firstDay, kg > 0, let lms = lms(day: day), lms.m > 0, lms.s > 0 else { return nil }
        if abs(lms.l) < 1e-9 { return log(kg / lms.m) / lms.s }
        return (pow(kg / lms.m, lms.l) - 1) / (lms.l * lms.s)
    }

    /// Where `kilograms` sits at `day` against all nine lines (even where fewer are drawn).
    public func position(kilograms kg: Double, day: Int) -> CentilePosition? {
        guard let z = z(kilograms: kg, day: day) else { return nil }
        let lines = CentileLine.nine
        if let near = lines.min(by: { abs($0.z - z) < abs($1.z - z) }), abs(near.z - z) <= CentilePosition.onLine {
            return .on(near)
        }
        guard let first = lines.first, let last = lines.last else { return nil }
        if z < first.z { return .below(first) }
        if z > last.z { return .above(last) }
        guard let lower = lines.last(where: { $0.z < z }), let upper = lines.first(where: { $0.z > z }) else { return nil }
        return .between(lower, upper)
    }

    /// A line's weight in kg at `day`, from 2 weeks to the data's last day.
    public func kilograms(_ line: CentileLine, day: Int) -> Double? {
        guard day >= Self.firstDay else { return nil }
        return lms(day: day)?.value(atZ: line.z)
    }

    /// Reads the WHO's `weianthro.txt` (tab-separated: sex, age in days, l, m, s, with a header;
    /// sex 1 is boys, 2 girls) for `chart`. Nil for `.off`, or when the text holds no unbroken run
    /// of days from 0 for it.
    public static func read(_ text: String, chart: GrowthChart) -> WeightForAge? {
        let sex: String
        switch chart {
        case .boys: sex = "1"
        case .girls: sex = "2"
        case .off: return nil
        }
        var byDay: [Int: LMS] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let cells = line.split(whereSeparator: { $0 == "\t" || $0 == "," || $0 == " " }).map(String.init)
            guard cells.count >= 5, cells[0] == sex, let day = Int(cells[1]), day >= 0,
                  let l = Double(cells[2]), let m = Double(cells[3]), let s = Double(cells[4]), m > 0, s > 0
            else { continue }
            byDay[day] = LMS(l: l, m: m, s: s)
        }
        var days: [LMS] = []
        while let next = byDay[days.count] { days.append(next) }
        return days.isEmpty ? nil : WeightForAge(chart: chart, days: days)
    }
}

extension SettingKey {
    /// "Which growth chart?" (`GrowthChart`): its own encrypted Setting record, so two phones
    /// choosing at once follow the usual later-change rule (Codex review of the plan, 13).
    public static let growthChart = "growthChart"
}

extension HouseholdData {
    /// Nil until a parent chooses.
    public var growthChart: GrowthChart? { setting(GrowthChart.self, SettingKey.growthChart) }

    public mutating func setGrowthChart(_ chart: GrowthChart, now: Date) {
        guard growthChart != chart else { return }
        putSetting(chart, key: SettingKey.growthChart, now: now)
    }
}

/// A baby's age in whole days on `date`, from `birthDate`; nil before the birth.
public func ageInDays(on date: PlainDate, birthDate: PlainDate) -> Int? {
    let days = date.days(since: birthDate)
    return days >= 0 ? days : nil
}
