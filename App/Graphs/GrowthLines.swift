import Charts
import FeedingCore
import SwiftUI

// The growth chart's lines behind the weights (Parent A, 29 Nov 2026, `docs/planning/18-feeds-per-kilo.md`,
// FP1 C, FP4 A, FP7 A; Codex's review of the plan, 12 to 14): the UK-WHO chart's 9 lines, thin and
// muted, from 2 weeks old, on the weight tile and the weight page, each named at its end.
// No shading, no colours by band, no words about where a weight sits; nothing for the AI.

/// The WHO weight-for-age data, from the private file `Private/weianthro.txt` (FP10). A build
/// without it (CI) has none, and the weight graph is drawn as before.
enum GrowthData {
    private static let text: String? = Bundle.main.url(forResource: "weianthro", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    private static let girls = text.flatMap { WeightForAge.read($0, chart: .girls) }
    private static let boys = text.flatMap { WeightForAge.read($0, chart: .boys) }

    static var isAvailable: Bool { girls != nil && boys != nil }

    static func table(_ chart: GrowthChart?) -> WeightForAge? {
        switch chart {
        case .girls: girls
        case .boys: boys
        case .off, nil: nil
        }
    }
}

/// What the weight graph can draw: the lines need the data, a choice of girls or boys, the birth
/// date, and weights within the data's days. Otherwise the plain weight line, as before.
struct GrowthLinesModel {
    struct Point: Identifiable, Hashable {
        let id: String
        let day: Double
        let kg: Double
    }

    let table: WeightForAge
    let chart: GrowthChart
    let weights: [Point]
    /// The days along the bottom.
    let days: ClosedRange<Double>
    /// The kilograms up the side, fitted to the lines in view and the weights.
    let kilograms: ClosedRange<Double>
    /// The latest weight and where it sits between the lines, the red book's way (FP11): nil
    /// before 2 weeks old.
    let latest: (point: Point, position: CentilePosition)?

    init?(weights entries: [WeightEntry], birthDate: PlainDate?, chart: GrowthChart?, zone: TimeZone) {
        guard let birthDate, let chart, let table = GrowthData.table(chart), !entries.isEmpty else { return nil }
        let points = entries.compactMap { entry -> Point? in
            guard let age = ageInDays(on: PlainDate(entry.at, in: zone), birthDate: birthDate) else { return nil }
            return Point(id: entry.id, day: Double(age), kg: Double(entry.grams) / 1000)
        }
        guard points.count == entries.count, let latest = points.map(\.day).max(), latest <= Double(table.lastDay) else { return nil }
        self.table = table
        self.chart = chart
        weights = points
        self.latest = points.last.flatMap { last in
            table.position(kilograms: last.kg, day: Int(last.day)).map { (last, $0) }
        }
        // From birth to two weeks past the latest weight (at least 6 weeks), within the data.
        let end = min(Double(table.lastDay), max(42, latest + 14))
        days = 0...end
        let lowLine = table.kilograms(CentileLine.nine[0], day: WeightForAge.firstDay) ?? 2
        let highLine = table.kilograms(CentileLine.nine[8], day: Int(end)) ?? 6
        let kgs = points.map(\.kg)
        let low = min(lowLine, kgs.min() ?? lowLine) - 0.2
        let high = max(highLine, kgs.max() ?? highLine) + 0.2
        kilograms = (low * 2).rounded(.down) / 2...(high * 2).rounded(.up) / 2
    }

    /// A line's points, every 2 days from 2 weeks to the end.
    func points(_ line: CentileLine) -> [(day: Double, kg: Double)] {
        stride(from: WeightForAge.firstDay, through: Int(days.upperBound), by: 2).compactMap { day in
            table.kilograms(line, day: day).map { (Double(day), $0) }
        }
    }
}

/// The weight graph with the lines: the tile's (small, lines unnamed) and the page's (named).
struct GrowthLinesChart: View {
    let model: GrowthLinesModel
    var selected: String?
    var height: CGFloat = 140
    /// The page names each line at its end.
    var named = false
    let pick: (String) -> Void

    var body: some View {
        Chart {
            ForEach(CentileLine.shown) { line in
                ForEach(model.points(line), id: \.day) { point in
                    LineMark(x: .value("Age", point.day), y: .value("kg", point.kg), series: .value("Line", line.name))
                        .foregroundStyle(Theme.textMuted.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                        .interpolationMethod(.catmullRom)
                }
                if named, let last = model.points(line).last {
                    PointMark(x: .value("Age", last.day), y: .value("kg", last.kg))
                        .symbolSize(0)
                        .annotation(position: .trailing, spacing: 2) {
                            Text(line.name).font(.system(size: 9, weight: .semibold, design: .rounded)).foregroundStyle(Theme.textMuted)
                        }
                }
            }
            ForEach(model.weights) { weight in
                LineMark(x: .value("Age", weight.day), y: .value("kg", weight.kg), series: .value("Line", "weights"))
                    .foregroundStyle(Theme.primary)
                    .lineStyle(StrokeStyle(lineWidth: 2.4, lineJoin: .round))
                PointMark(x: .value("Age", weight.day), y: .value("kg", weight.kg))
                    .foregroundStyle(Theme.primary)
                    .symbolSize(weight.id == selected ? 120 : 40)
                    .opacity(selected == nil || weight.id == selected ? 1 : 0.45)
            }
            // Where the latest weight sits between the lines (Parent A's choice A, 30 Nov 2026).
            if let latest = model.latest {
                PointMark(x: .value("Age", latest.point.day), y: .value("kg", latest.point.kg))
                    .symbolSize(0)
                    .annotation(position: .top, spacing: 6) {
                        Text(GrowthText.position(latest.position))
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.text)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.background, in: Capsule())
                    }
            }
        }
        .chartXScale(domain: model.days)
        .chartYScale(domain: model.kilograms)
        .chartXAxis {
            AxisMarks(values: GrowthText.dayMarks(model.days)) { value in
                AxisGridLine().foregroundStyle(Theme.track)
                AxisValueLabel {
                    if let day = value.as(Double.self) {
                        Text(GrowthText.age(day, span: model.days.upperBound)).feedText(.small).foregroundStyle(Theme.textMuted)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(Theme.track)
                AxisValueLabel {
                    if let kg = value.as(Double.self) {
                        Text(String(format: "%.0f kg", kg)).feedText(.small).foregroundStyle(Theme.textMuted)
                    }
                }
            }
        }
        .padding(.trailing, named ? 34 : 0)
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle()
                    .fill(.clear)
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        guard let plot = proxy.plotFrame else { return }
                        let x = location.x - geometry[plot].origin.x
                        guard let day: Double = proxy.value(atX: x),
                              let nearest = model.weights.min(by: { abs($0.day - day) < abs($1.day - day) }) else { return }
                        pick(nearest.id)
                    }
            }
        }
        .frame(height: height)
        .padding(.top, 4)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityRepresentation {
            VStack {
                Text(GrowthText.spokenAbout(model.chart))
                if let latest = model.latest {
                    Text("Latest weight: " + GrowthText.position(latest.position, spoken: true))
                }
                ForEach(model.weights) { weight in
                    Button(GrowthText.spokenWeight(weight)) { pick(weight.id) }
                        .accessibilityAddTraits(weight.id == selected ? .isSelected : [])
                }
            }
        }
        .accessibilityIdentifier("growthLines")
    }
}

/// "Which growth chart?": asked once where the chart would first show (FP4: girls and boys have
/// their own charts), and changeable in Settings. "No lines" for a baby born before 37 weeks
/// until corrected age is built (Codex review of the plan, 14).
struct GrowthChartQuestion: View {
    let choose: (GrowthChart) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Which growth chart?").feedText(.label).foregroundStyle(Theme.textMuted)
            Text("The red book's lines behind the weights. Girls and boys have their own charts.")
                .feedText(.small)
                .foregroundStyle(Theme.textMuted)
            HStack(spacing: 8) {
                ForEach(GrowthChart.allCases, id: \.self) { chart in
                    Button { choose(chart) } label: {
                        Text(GrowthText.choice(chart))
                            .feedText(.chip)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(Theme.background, in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityIdentifier("growthChart-\(chart.rawValue)")
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}

enum GrowthText {
    static func choice(_ chart: GrowthChart) -> String {
        switch chart {
        case .girls: "Girls"
        case .boys: "Boys"
        case .off: "No lines"
        }
    }

    /// Under the tile's chart.
    static func tileAbout(_ chart: GrowthChart) -> String {
        "Lines: the growth chart for \(chart == .girls ? "girls" : "boys"), from 2 weeks."
    }

    /// Under the page's chart.
    static func pageAbout(_ chart: GrowthChart) -> String {
        "Lines from the WHO's weight-for-age data for \(chart == .girls ? "girls" : "boys"), from 2 weeks old: every other line of the red book's chart. For a baby born before 37 weeks the red book uses corrected age, which this chart doesn't yet: choose \"No lines\" in Settings."
    }

    static func spokenAbout(_ chart: GrowthChart) -> String {
        "Weights, with the growth chart's lines for \(chart == .girls ? "girls" : "boys") behind them."
    }

    static func spokenWeight(_ weight: GrowthLinesModel.Point) -> String {
        "\(age(weight.day, span: 0, spoken: true)): \(String(format: "%.2f", weight.kg)) kilograms"
    }

    /// Where a weight sits, the red book's way: "On the 50th", "25th–50th", "Below the 0.4th";
    /// spoken, "between the 25th and 50th". A position only: never "low", "high" or "normal".
    static func position(_ position: CentilePosition, spoken: Bool = false) -> String {
        switch position {
        case .on(let line): "On the \(line.name)"
        case .between(let lower, let upper): spoken ? "between the \(lower.name) and \(upper.name)" : "\(lower.name)–\(upper.name)"
        case .below(let line): "Below the \(line.name)"
        case .above(let line): "Above the \(line.name)"
        }
    }

    /// The marks along the bottom: every 2 weeks, or every 4 weeks past 16 weeks, or every 3 months
    /// past 6 months.
    static func dayMarks(_ days: ClosedRange<Double>) -> [Double] {
        let step: Double = days.upperBound > 182 ? 91 : days.upperBound > 112 ? 28 : 14
        return Array(stride(from: 0, through: days.upperBound, by: step))
    }

    /// "4 wk", or "3 mo" on a chart past 6 months.
    static func age(_ day: Double, span: Double, spoken: Bool = false) -> String {
        if span > 182 {
            let months = Int((day / 30.4375).rounded())
            return spoken ? "\(months) months old" : "\(months) mo"
        }
        let weeks = Int((day / 7).rounded())
        return spoken ? "\(weeks) weeks old" : "\(weeks) wk"
    }
}
