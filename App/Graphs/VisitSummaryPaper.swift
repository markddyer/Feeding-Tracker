import FeedingCore
import SwiftUI
import UniformTypeIdentifiers

// The paper copy of "For the health visitor" (HV3, `docs/planning/16-health-visitor-summary.md`):
// A4 pages, always in the day look, made when the share sheet asks for them, in the order of the
// screen: the top, the averages, the table (newest day first), then weight and medicines. Each part
// is measured and placed on a page with room for it, so nothing is cut off (Codex review, 2): up
// to 14 days usually fit on one page; a longer table goes on over the pages after, with its
// headings on each. It holds the baby's name and birth date and the counts; never notes, who did
// what, a medicine amount, AI words, firsts or photos.

/// The summary as a PDF file, for the share sheet: written to the exports folder, which goes at
/// the next launch (Codex review, 3).
struct VisitSummaryPDF: Transferable {
    let summary: VisitSummary
    let about: VisitAbout

    var fileName: String { VisitText.fileName(summary, about: about) }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { paper in
            let data = try await paper.data()
            let folder = MediaStore.exportsFolder.appendingPathComponent("visit-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent(paper.fileName)
            try data.write(to: file, options: .completeFileProtection)
            return SentTransferredFile(file)
        }
    }

    /// The pages drawn into one PDF. Throws rather than offering an empty file.
    @MainActor
    func data() throws -> Data {
        try VisitPaper.pdf(VisitPaper.plan(summary, about: about), summary: summary, about: about)
    }
}

/// The pages: what each holds, measured, and how they are drawn.
enum VisitPaper {
    /// A4 in points.
    static let size = CGSize(width: 595, height: 842)
    static let sideMargin: CGFloat = 36
    static let topMargin: CGFloat = 34
    static let gap: CGFloat = 12
    static var contentWidth: CGFloat { size.width - 2 * sideMargin }
    /// A table starts on a fresh page rather than leave fewer rows than this at a page's foot.
    static let fewestRows = 5

    enum DrawError: Error { case couldNotDraw }

    /// One part of a page, in the screen's order.
    enum Section: Hashable {
        case top
        case averages
        /// The name and span over a table that goes on from the page before.
        case tableTitle
        case table([VisitDay], showsAverage: Bool)
        /// Weight and medicines.
        case extras
    }

    /// The room on a page for its parts: the page less its margins, the foot, and the two gaps
    /// around the space that pushes the foot down.
    @MainActor
    static var room: CGFloat {
        size.height - 2 * topMargin - 2 * gap - measure(VisitPaperFoot(number: 1, of: 2))
    }

    /// The pages, each a list of parts that fit on it.
    @MainActor
    static func plan(_ summary: VisitSummary, about: VisitAbout) -> [[Section]] {
        let available = room
        func height(_ section: Section) -> CGFloat { measure(VisitPaperSection(section: section, summary: summary, about: about)) }
        // The table's rows are all one line high: measure one row, two rows, and the averages.
        let sample = Array(summary.days.prefix(2))
        let one = height(.table(Array(sample.prefix(1)), showsAverage: false))
        let row = sample.count > 1 ? height(.table(sample, showsAverage: false)) - one : one / 2
        let average = height(.table(Array(sample.prefix(1)), showsAverage: true)) - one
        func tableHeight(_ rows: Int, _ withAverage: Bool) -> CGFloat {
            one + CGFloat(rows - 1) * row + (withAverage ? average : 0)
        }

        var pages: [[Section]] = [[]]
        var used: CGFloat = 0
        func spare() -> CGFloat { available - used - (pages[pages.count - 1].isEmpty ? 0 : gap) }
        func newPage() {
            pages.append([])
            used = 0
        }
        func place(_ section: Section, _ height: CGFloat) {
            if !pages[pages.count - 1].isEmpty && height > spare() { newPage() }
            used += (pages[pages.count - 1].isEmpty ? 0 : gap) + height
            pages[pages.count - 1].append(section)
        }

        place(.top, height(.top))
        place(.averages, height(.averages))
        var rows = Array(summary.days.reversed())
        while !rows.isEmpty {
            if pages[pages.count - 1].isEmpty { place(.tableTitle, height(.tableTitle)) }
            var fit = 0
            while fit < rows.count, tableHeight(fit + 1, fit + 1 == rows.count) <= spare() { fit += 1 }
            let freshPage = pages[pages.count - 1] == [.tableTitle]
            if fit < rows.count && fit < fewestRows && !freshPage {
                newPage()
                continue
            }
            fit = max(fit, 1)
            let last = fit == rows.count
            place(.table(Array(rows.prefix(fit)), showsAverage: last), tableHeight(fit, last))
            rows.removeFirst(fit)
        }
        if hasExtras(summary) { place(.extras, height(.extras)) }
        return pages.filter { !$0.isEmpty }
    }

    static func hasExtras(_ summary: VisitSummary) -> Bool {
        !summary.growth.isEmpty || summary.lastWeightBefore != nil || !summary.medicines.isEmpty
    }

    /// A part's height at the page's width.
    @MainActor
    static func measure<Content: View>(_ view: Content) -> CGFloat {
        let renderer = ImageRenderer(content: view.frame(width: contentWidth).fixedSize(horizontal: false, vertical: true)
            .environment(\.colorScheme, .light))
        renderer.proposedSize = ProposedViewSize(width: contentWidth, height: nil)
        renderer.scale = 1
        return renderer.uiImage?.size.height ?? 0
    }

    /// Draws each page into one PDF.
    @MainActor
    static func pdf(_ pages: [[Section]], summary: VisitSummary, about: VisitAbout) throws -> Data {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { throw DrawError.couldNotDraw }
        for (index, sections) in pages.enumerated() {
            let renderer = ImageRenderer(content: VisitPaperPage(sections: sections, summary: summary, about: about,
                                                                 number: index + 1, of: pages.count))
            renderer.proposedSize = ProposedViewSize(size)
            renderer.render { _, draw in
                context.beginPDFPage(nil)
                draw(context)
                context.endPDFPage()
            }
        }
        context.closePDF()
        guard data.length > 0 else { throw DrawError.couldNotDraw }
        return data as Data
    }
}

/// One A4 page, always the day look, in fixed sizes so it lays out the same on every phone.
struct VisitPaperPage: View {
    let sections: [VisitPaper.Section]
    let summary: VisitSummary
    let about: VisitAbout
    let number: Int
    let of: Int

    var body: some View {
        VStack(alignment: .leading, spacing: VisitPaper.gap) {
            ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                VisitPaperSection(section: section, summary: summary, about: about)
            }
            Spacer(minLength: 0)
            VisitPaperFoot(number: number, of: of)
        }
        .padding(.horizontal, VisitPaper.sideMargin)
        .padding(.vertical, VisitPaper.topMargin)
        .frame(width: VisitPaper.size.width, height: VisitPaper.size.height, alignment: .topLeading)
        .background(Color.white)
        // Always the day look, whatever the phone shows (as the journal's Share card).
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
    }
}

/// The foot of every page, with "Page 2 of 3" when there is more than one.
struct VisitPaperFoot: View {
    let number: Int
    let of: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Rectangle().fill(Theme.track).frame(height: 1)
            HStack {
                Text(VisitText.paperFoot)
                Spacer()
                if of > 1 { Text("Page \(number) of \(of)") }
            }
            .font(.system(size: 8.5, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.textMuted)
        }
    }
}

/// One part of a page.
struct VisitPaperSection: View {
    let section: VisitPaper.Section
    let summary: VisitSummary
    let about: VisitAbout

    var body: some View {
        Group {
            switch section {
            case .top:
                top
            case .averages:
                HStack(alignment: .top, spacing: 12) {
                    let blocks = VisitText.blocks(summary, zone: about.zone)
                    column(blocks.filter { $0.id == "feeds" || $0.id == "pumping" })
                    column(blocks.filter { $0.id != "feeds" && $0.id != "pumping" })
                }
            case .tableTitle:
                Text("\(about.name.isEmpty ? "" : about.name + " · ")\(VisitText.span(summary.from, summary.to, zone: about.zone, withYear: true)) · \(VisitText.dayByDay)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textMuted)
            case .table(let days, let showsAverage):
                VisitPaperTable(days: days, summary: summary, zone: about.zone, showsAverage: showsAverage)
            case .extras:
                HStack(alignment: .top, spacing: 12) {
                    column(summary.growth.isEmpty && summary.lastWeightBefore == nil ? [] : [VisitText.growthBlock(summary, zone: about.zone)])
                    column(summary.medicines.isEmpty ? [] : [VisitText.medicinesBlock(summary)])
                }
            }
        }
        .foregroundStyle(Theme.text)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The baby's name, birth date and age; the span and when it was made.
    private var top: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(about.name.isEmpty ? VisitText.title : about.name)
                        .font(.custom("Fredoka-SemiBold", fixedSize: 24))
                    if let born = VisitText.born(about, on: PlainDate(about.made, in: about.zone)) {
                        Text(born).font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(Theme.textMuted)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(VisitText.fromOurLog)
                    Text("\(VisitText.span(summary.from, summary.to, zone: about.zone, withYear: true)) · \(VisitText.dayCount(summary))")
                    Text(VisitText.made(about))
                }
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textMuted)
                .multilineTextAlignment(.trailing)
            }
            Rectangle().fill(Theme.primary).frame(height: 3)
        }
    }

    /// Blocks one under another, each in a thin box.
    private func column(_ blocks: [VisitText.Block]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(blocks) { block in
                VStack(alignment: .leading, spacing: 3) {
                    Text(block.title.uppercased())
                        .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                        .tracking(0.6)
                        .foregroundStyle(Theme.textMuted)
                    ForEach(block.lines) { line in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(line.label)
                            Spacer(minLength: 4)
                            paperValue(line)
                        }
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.surface, lineWidth: 1.2))
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func paperValue(_ line: VisitText.Line) -> some View {
        if line.colours.isEmpty {
            (Text(line.value).fontWeight(.heavy) + Text(line.note.map { " " + $0 } ?? "").foregroundStyle(Theme.textMuted))
                .multilineTextAlignment(.trailing)
        } else {
            HStack(spacing: 6) {
                ForEach(line.colours) { count in
                    HStack(spacing: 3) {
                        Circle().fill(VisitText.swatch(count.colour)).frame(width: 7, height: 7)
                            .overlay(Circle().stroke(Theme.textMuted, lineWidth: count.colour == .pale ? 0.8 : 0))
                        Text("\(CareText.colourName(count.colour)) \(count.count)").fontWeight(.heavy)
                    }
                }
            }
        }
    }
}

/// The day-by-day table on paper.
struct VisitPaperTable: View {
    let days: [VisitDay]
    let summary: VisitSummary
    let zone: TimeZone
    let showsAverage: Bool

    var body: some View {
        let columns = VisitText.columns(summary)
        Grid(alignment: .trailing, horizontalSpacing: 8, verticalSpacing: 3.5) {
            // Every cell may widen, so the columns share the page's width evenly.
            GridRow(alignment: .bottom) {
                Text(VisitText.dayHeading.uppercased()).frame(maxWidth: .infinity, alignment: .leading)
                ForEach(columns) {
                    Text($0.heading.uppercased()).multilineTextAlignment(.trailing).fixedSize()
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .font(.system(size: 8, weight: .heavy, design: .rounded))
            .foregroundStyle(Theme.textMuted)
            ForEach(days) { day in
                Rectangle().fill(Theme.surface).frame(height: 0.8).gridCellUnsizedAxes(.horizontal)
                GridRow {
                    Text(VisitText.shortDay(day.date, zone: zone)).foregroundStyle(Theme.textMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(columns) { Text($0.value(day)).frame(maxWidth: .infinity, alignment: .trailing) }
                }
            }
            if showsAverage {
                Rectangle().fill(Theme.textMuted).frame(height: 1.4).gridCellUnsizedAxes(.horizontal)
                GridRow {
                    Text(VisitText.aDay).frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(columns) { Text($0.average(summary)).frame(maxWidth: .infinity, alignment: .trailing) }
                }
                .fontWeight(.heavy)
            }
        }
        .font(.system(size: 10, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension VisitText {
    static let fromOurLog = "From our own log in Little Log"
    static let paperFoot = "The parents' own log, added up by the app. Days run midnight to midnight. Not a medical record."

    /// "Born Sat 24 Oct 2026 · 5 weeks old", the age on the day it was made.
    static func born(_ about: VisitAbout, on day: PlainDate) -> String? {
        guard let birth = about.birthDate else { return nil }
        let date = dayWords(birth, zone: about.zone, year: true)
        return (["Born \(date)", age(about, on: day)] as [String?]).compactMap { $0 }.joined(separator: " · ")
    }

    /// "Made Sat 28 Nov 2026, 15:20".
    static func made(_ about: VisitAbout) -> String {
        let day = dayWords(PlainDate(about.made, in: about.zone), zone: about.zone, year: true)
        let time = about.made.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: about.zone))
        return "Made \(day), \(time)"
    }
}
