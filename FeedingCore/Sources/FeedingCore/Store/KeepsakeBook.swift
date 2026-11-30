import Foundation

// The keepsake book (`docs/planning/19-keepsake-book.md`): a printable A4 book of the baby's firsts,
// one page each, oldest first, with a front page. This part decides what the book holds and where
// each first's photos go on its page; the app draws the pages (`App/Journal/KeepsakeBook.swift`).
// It holds the baby's name, the firsts' titles, dates, ages and notes, and their photos; never who
// logged a first, and nothing from the feeds.

/// What the keepsake book holds, before it is drawn.
public struct KeepsakeBook: Hashable, Sendable {
    /// One first, on its own page (or pages, when its note is long).
    public struct First: Hashable, Sendable, Identifiable {
        public var id: String
        public var title: String
        /// "6 weeks · 19 Oct 2026", or "19 Oct 2026" with no birth date. Always with the year:
        /// a book is read years later (D31).
        public var dateLine: String
        public var note: String
        /// Its photos and videos in the first's own order, cover first; at most 4. Items left out
        /// ("Save without these") are not here.
        public var media: [String]
        /// Where each item's crop centre is, for the photo's box on the page (D39's square crop,
        /// used as the point to keep in view).
        public var crops: [String: MediaCrop]

        public init(id: String, title: String, dateLine: String, note: String, media: [String], crops: [String: MediaCrop]) {
            self.id = id
            self.title = title
            self.dateLine = dateLine
            self.note = note
            self.media = media
            self.crops = crops
        }
    }

    /// The baby's name; empty when none was given.
    public var name: String
    /// "Born 7 Sep 2026 · 12 firsts", or "12 firsts" with no birth date.
    public var bornLine: String
    /// The front page's photo (KB2): the cover of the oldest first that has one. Nil when no first
    /// has a photo, and the front page shows its theme's big drawing instead.
    public var coverMedia: String?
    public var coverCrop: MediaCrop
    /// Oldest first.
    public var firsts: [First]

    public init(name: String, bornLine: String, coverMedia: String?, coverCrop: MediaCrop, firsts: [First]) {
        self.name = name
        self.bornLine = bornLine
        self.coverMedia = coverMedia
        self.coverCrop = coverCrop
        self.firsts = firsts
    }

    /// Every photo and video the book draws, in page order, each once.
    public var mediaIDs: [String] {
        var seen = Set<String>()
        return firsts.flatMap(\.media).filter { seen.insert($0).inserted }
    }

    /// "Firsts", or "Robin's firsts", for the file's name.
    public var fileTitle: String {
        name.isEmpty ? "Firsts" : "\(name)'s firsts"
    }
}

extension HouseholdData {
    /// The keepsake book of `babyID`'s firsts. `leavingOut`: items that couldn't be fetched
    /// ("Save without these"): left off their pages, and off the front page.
    public func keepsakeBook(babyID: String, leavingOut: Set<String> = []) -> KeepsakeBook {
        let timeZone = householdSettings.timeZone
        let birth = birthDate(babyID: babyID)
        let name = PayloadCoder.decode(BabyPayload.self, from: plainRecord(.baby, babyID)?.payload)?.name
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let firsts = milestones(babyID: babyID).map { first -> KeepsakeBook.First in
            let day = PlainDate(first.event.startedAt, in: timeZone)
            let details = first.payload?.milestone
            let age = birth.flatMap { BabyAge(on: day, birthDate: $0) }
            let dateLine = ([age?.words].compactMap { $0 } + [FirstsListRow.words(day, withYear: true)]).joined(separator: " · ")
            let media = Array((details?.media ?? []).filter { !leavingOut.contains($0) }.prefix(MilestoneLimits.mediaItems))
            return KeepsakeBook.First(id: first.id, title: details?.title ?? "First", dateLine: dateLine,
                                      note: (first.payload?.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                                      media: media, crops: (details?.crops ?? [:]).filter { media.contains($0.key) })
        }
        let count = firsts.count == 1 ? "1 first" : "\(firsts.count) firsts"
        let born = birth.map { "Born \(FirstsListRow.words($0, withYear: true))" }
        let cover = firsts.first { !$0.media.isEmpty }
        return KeepsakeBook(name: name, bornLine: ([born].compactMap { $0 } + [count]).joined(separator: " · "),
                            coverMedia: cover?.media.first,
                            coverCrop: cover.flatMap { first in first.media.first.flatMap { first.crops[$0] } } ?? .middle,
                            firsts: firsts)
    }
}

/// Where things go on a keepsake page, in points on an A4 page (595 × 842, top left at 0, 0).
/// The drawings keep to the top right corner and the foot (KB3), so the words and photos stay in
/// the column between them.
public enum KeepsakeLayout {
    public struct Box: Hashable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }

        public var maxY: Double { y + height }
    }

    public static let pageWidth = 595.0
    public static let pageHeight = 842.0
    /// The coloured part of the page stops this far from the edge: a home printer can't print to
    /// the edge, so the white edge looks the same on every printer (KB3).
    public static let edge = 17.0
    public static let margin = 52.0
    public static var contentWidth: Double { pageWidth - 2 * margin }
    /// The words at the top stop short of the top right corner, where the drawings are.
    public static let headerWidth = 360.0
    /// The top right corner's drawings reach this far down; photos start below it.
    public static let photosTop = 160.0
    /// The foot's drawings and the page number start here; words and photos end above it.
    public static let footTop = 742.0
    public static let gap = 12.0

    /// The photos' block for `count` items (1 to 4; KB1, "the photos share the page"), at its full
    /// height: 1 is one wide photo; 2 side by side; 3 one wide over two; 4 two by two.
    public static func photoBoxes(count: Int, top: Double, heightScale: Double = 1) -> [Box] {
        let width = contentWidth, half = (width - gap) / 2, x = margin
        let scale = min(max(heightScale, 0.3), 1)
        switch count {
        case ..<1:
            return []
        case 1:
            return [Box(x: x, y: top, width: width, height: 368 * scale)]
        case 2:
            let height = 300 * scale
            return [Box(x: x, y: top, width: half, height: height), Box(x: x + half + gap, y: top, width: half, height: height)]
        case 3:
            let wide = 230 * scale, small = 180 * scale
            return [Box(x: x, y: top, width: width, height: wide),
                    Box(x: x, y: top + wide + gap, width: half, height: small),
                    Box(x: x + half + gap, y: top + wide + gap, width: half, height: small)]
        default:
            let height = 200 * scale
            return [Box(x: x, y: top, width: half, height: height), Box(x: x + half + gap, y: top, width: half, height: height),
                    Box(x: x, y: top + height + gap, width: half, height: height),
                    Box(x: x + half + gap, y: top + height + gap, width: half, height: height)]
        }
    }

    /// The part of a `width` × `height` photo that shows in a box of `aspect` (width over height):
    /// as much of the photo as fits, centred on `crop` and moved as little as needed to stay inside
    /// the photo. In the photo's own pixels, top left at 0, 0.
    public static func visiblePart(width: Double, height: Double, aspect: Double, crop: MediaCrop) -> Box {
        guard width > 0, height > 0, aspect > 0, aspect.isFinite else { return Box(x: 0, y: 0, width: max(width, 0), height: max(height, 0)) }
        if width / height > aspect {
            // A wider photo than the box: all of its height, part of its width.
            let shown = height * aspect
            let centre = min(max(crop.x * width, shown / 2), width - shown / 2)
            return Box(x: centre - shown / 2, y: 0, width: shown, height: height)
        }
        let shown = width / aspect
        let centre = min(max(crop.y * height, shown / 2), height - shown / 2)
        return Box(x: 0, y: centre - shown / 2, width: width, height: shown)
    }
}
