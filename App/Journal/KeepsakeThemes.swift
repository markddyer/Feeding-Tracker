import SwiftUI

// The keepsake book's themes (`docs/planning/19-keepsake-book.md`, KB3; the parents' picks from
// `designs/keepsake-book-20261130/round2.html` in the gstack design folder): Plain, Starry night,
// Clouds and balloons, Garden and By the sea. Every drawing is a path the app draws itself, in A4
// points (595 × 842, top left at 0, 0), so it stays sharp at any print size and the PDF stays
// small. Our own simple drawings, no characters from films or books. The drawings keep to the top
// right corner and the foot of a page (and the front page's foot), never on a photo or the words.
// These colours are the paper's only: the book is always the day look.

/// One drawn mark: a path, filled or stroked.
struct KeepsakeMark {
    var path: Path
    var fill: UInt32?
    var stroke: UInt32?
    var lineWidth: CGFloat = 0
    var opacity: Double = 1
}

enum KeepsakeTheme: String, CaseIterable, Identifiable {
    case plain, stars, clouds, garden, sea

    var id: String { rawValue }

    var name: String {
        switch self {
        case .plain: "Plain"
        case .stars: "Starry night"
        case .clouds: "Clouds and balloons"
        case .garden: "Garden"
        case .sea: "By the sea"
        }
    }

    /// What it shows, for VoiceOver and the chooser.
    var about: String {
        switch self {
        case .plain: "White, with the sparkle. Least ink."
        case .stars: "Soft blue, a sleepy moon, stars, a planet and a shooting star."
        case .clouds: "Pale sky, clouds, hot-air balloons, kites and birds."
        case .garden: "Pale green, tulips, daisies, bluebells, ladybirds and butterflies."
        case .sea: "Sea-glass green, a boat on the waves, fish, a crab, a starfish, shells and seaweed."
        }
    }

    /// The page's colour, inside its thin white edge.
    var paper: UInt32 {
        switch self {
        case .plain: 0xFFFFFF
        case .stars: 0xE9ECF8
        case .clouds: 0xE5F1F8
        case .garden: 0xEEF4E4
        case .sea: 0xE2F0EE
        }
    }

    /// A first's page: the top right corner.
    var pageTop: [KeepsakeMark] {
        var pen = Pen()
        switch self {
        case .plain:
            pen.twinkle(528, 72, 15, 0x745F4E); pen.twinkle(552, 104, 7, 0xB7A694)
        case .stars:
            pen.moon(532, 74, 26, 0xEFC46A); pen.twinkle(476, 50, 9, 0x8E98CF); pen.twinkle(563, 130, 6, 0x8E98CF)
            pen.planet(468, 112, 8, 0xF2A38C, 0xC9B6E4); pen.dot(440, 78, 2.6, 0xB8BFE3); pen.dot(512, 134, 2.2, 0xB8BFE3)
        case .clouds:
            pen.cloud(424, 62, 100, 0xFFFFFF); pen.hotAir(542, 92, 13, 0xF2A38C, 0xF7CFA0)
            pen.kite(486, 100, 11, 0x9CC7A4, 0xC6E2CB, 0x9DB3C2, tilt: -14)
        case .garden:
            // Only flower heads come in from a corner (the parents' ask, 30 Nov 2026).
            pen.flower(546, 58, 12, 0xF4B6A6, 0xF2D27A); pen.daisy(512, 44, 9); pen.flower(562, 94, 8, 0xF7CFA0, 0xF2D27A)
            pen.ladybird(524, 86, 6, 35); pen.butterfly(456, 54, 13, -15, 0xF2C66D, 0xF7CFA0)
        case .sea:
            pen.fish(498, 72, 17, 0xF2C66D, facingRight: true); pen.roundFish(552, 116, 10, 0xF2A38C, 0xF7CFA0)
            pen.ring(540, 44, 5, 0x8CC3C0); pen.ring(552, 60, 3.4, 0x8CC3C0); pen.ring(452, 104, 3.6, 0x8CC3C0)
        }
        return pen.marks
    }

    /// A first's page with photos: the foot. A page with the big drawing has none (the parents'
    /// ask, 30 Nov 2026: the big drawing grows from the foot in their place).
    var pageFoot: [KeepsakeMark] {
        var pen = Pen()
        switch self {
        case .plain:
            break
        case .stars:
            pen.cloud(34, 798, 92, 0xF6F7FD); pen.twinkle(146, 788, 6, 0xA9B1DD); pen.dot(176, 806, 2.4, 0xB8BFE3)
            pen.dot(430, 810, 2.4, 0xB8BFE3); pen.shootingStar(462, 800, 8, 0xEFC46A); pen.twinkle(552, 790, 9, 0x8E98CF)
        case .clouds:
            pen.cloud(34, 792, 112, 0xFFFFFF); pen.bird(170, 778, 7, 0x8FA7B5); pen.bird(190, 770, 5, 0x8FA7B5)
            pen.hotAir(472, 770, 17, 0xF2C66D, 0xFFF1CC); pen.cloud(486, 798, 84, 0xFFFFFF)
        case .garden:
            pen.plant(50, 825, 66, 5, .tulip, 0xEE9C86); pen.plant(84, 825, 46, -5, .daisy); pen.tuft(110, 825, 18)
            pen.plant(134, 825, 56, 18, .bell, 0xA9C4EA); pen.tuft(452, 825, 16); pen.plant(482, 825, 52, -6, .round, 0xC9B6E4)
            pen.plant(516, 825, 70, 4, .tulip, 0xF7CFA0); pen.plant(552, 825, 40, 6, .daisy); pen.ladybird(517, 788, 6, -84)
        case .sea:
            pen.seaweed(44, 825, 58, 0x7FB59F); pen.seaweed(58, 825, 40, 0x9CC7B4); pen.starfish(96, 796, 12, 0xF2A38C, 12)
            pen.shell(136, 804, 11, 0xF7CFA0, -14); pen.crab(186, 806, 9, 0xE9A27B)
            // The boat sits in the waves, never above them (the parents' ask, 30 Nov 2026).
            pen.boat(440, 790, 46, 0xE9A27B, 0xFFFFFF)
            pen.wave(410, 802, 168, 6, 0x8CC3C0, step: 37.5); pen.wave(410, 815, 168, 5, 0xB5D9D6, step: 37.5)
        }
        return pen.marks
    }

    /// The front page: its top strip and the corner beside the name.
    var cover: [KeepsakeMark] {
        var pen = Pen()
        switch self {
        case .plain:
            pen.twinkle(500, 680, 38, 0x745F4E); pen.twinkle(545, 620, 14, 0xB7A694); pen.twinkle(450, 760, 10, 0xB7A694)
        case .stars:
            // The moon clear of the cloud here; only the big drawing puts a cloud in front of it.
            pen.moon(506, 676, 44, 0xEFC46A); pen.cloud(370, 796, 120, 0xF6F7FD); pen.planet(404, 636, 14, 0x9CC7A4, 0xF2C66D)
            pen.twinkle(560, 606, 9, 0x8E98CF); pen.twinkle(450, 590, 6, 0xA9B1DD); pen.dot(380, 712, 3, 0xB8BFE3)
            pen.dot(560, 790, 3, 0xB8BFE3); pen.twinkle(540, 756, 7, 0xA9B1DD)
            pen.shootingStar(80, 66, 9, 0xEFC46A); pen.dot(190, 54, 2.6, 0xB8BFE3); pen.twinkle(300, 60, 6, 0xA9B1DD)
            pen.dot(420, 68, 2.6, 0xB8BFE3); pen.twinkle(530, 56, 9, 0x8E98CF)
        case .clouds:
            pen.sun(84, 60, 16, 0xF2C66D); pen.cloud(150, 68, 90, 0xFFFFFF); pen.bird(320, 56, 7, 0x8FA7B5); pen.bird(342, 48, 5, 0x8FA7B5)
            pen.cloud(440, 68, 90, 0xFFFFFF); pen.hotAir(482, 640, 40, 0xF2A38C, 0xF7CFA0)
            pen.hotAir(398, 688, 16, 0x9CC7A4, 0xD9EEDD); pen.hotAir(556, 716, 12, 0xC9B6E4, 0xEDE6F6); pen.cloud(360, 788, 140, 0xFFFFFF)
        case .garden:
            pen.flower(48, 58, 11, 0xF7CFA0, 0xF2D27A); pen.daisy(80, 48, 8); pen.flower(74, 82, 7, 0xF4B6A6, 0xF2D27A)
            pen.butterfly(300, 62, 14, 12, 0xA9C4EA, 0xC9B6E4); pen.butterfly(548, 604, 12, -20, 0xF4B6A6, 0xF7CFA0)
            pen.tuft(352, 825, 24); pen.plant(380, 825, 116, 30, .bell, 0xA9C4EA); pen.plant(430, 825, 140, -8, .tulip, 0xEE9C86)
            pen.plant(478, 825, 176, 6, .round, 0xF4B6A6); pen.plant(524, 825, 118, 8, .daisy); pen.plant(558, 825, 92, 4, .tulip, 0xC9B6E4)
            pen.tuft(500, 825, 22); pen.ladybird(456, 752, 8, -150); pen.ladybird(559, 791, 7, -86)
        case .sea:
            // Fish swim both ways, and none sits above the waves.
            pen.fish(68, 60, 14, 0xF2A38C, facingRight: true); pen.ring(112, 48, 4, 0x8CC3C0); pen.ring(124, 64, 3, 0x8CC3C0)
            pen.roundFish(452, 58, 11, 0xF2C66D, 0xFFFFFF); pen.ring(420, 50, 3.4, 0x8CC3C0)
            pen.boat(410, 713, 124, 0xE9A27B, 0xFFFFFF)
            pen.wave(330, 742, 248, 8, 0x8CC3C0, width: 4, step: 59); pen.wave(330, 762, 248, 6, 0xB5D9D6, width: 4, step: 59)
            pen.starfish(380, 800, 14, 0xF2A38C, -8); pen.shell(430, 810, 12, 0xF7CFA0, 10); pen.crab(500, 800, 12, 0xE9A27B)
            pen.seaweed(556, 825, 52, 0x7FB59F)
        }
        return pen.marks
    }

    /// The big drawing in `rect` for a page or front page with no photo. On a first's page, `rect`
    /// ends at the foot of the coloured page, so things that grow stand on it; the middle of the
    /// foot stays clear for the page number.
    func hero(_ rect: CGRect) -> [KeepsakeMark] {
        var pen = Pen()
        let x = rect.minX, y = rect.minY, w = rect.width, h = rect.height
        switch self {
        case .plain:
            pen.twinkle(x + w * 0.5, y + h * 0.42, min(w, h) * 0.26, 0xE6DCD0)
            pen.twinkle(x + w * 0.78, y + h * 0.14, min(w, h) * 0.08, 0xE6DCD0)
        case .stars:
            pen.moon(x + w * 0.5, y + h * 0.4, h * 0.22, 0xEFC46A); pen.cloud(x + w * 0.32, y + h * 0.62, w * 0.36, 0xF6F7FD)
            pen.planet(x + w * 0.18, y + h * 0.28, 16, 0xF2A38C, 0xC9B6E4); pen.shootingStar(x + w * 0.66, y + h * 0.1, 12, 0xEFC46A)
            pen.twinkle(x + w * 0.84, y + h * 0.36, 11, 0x8E98CF); pen.twinkle(x + w * 0.22, y + h * 0.8, 9, 0xA9B1DD)
            pen.twinkle(x + w * 0.82, y + h * 0.84, 13, 0x8E98CF); pen.dot(x + w * 0.08, y + h * 0.54, 3, 0xB8BFE3)
            pen.dot(x + w * 0.92, y + h * 0.6, 3, 0xB8BFE3); pen.planet(x + w * 0.86, y + h * 0.64, 7, 0x9CC7A4, 0xF2C66D)
        case .clouds:
            pen.cloud(x + w * 0.02, y + h * 0.82, w * 0.36, 0xFFFFFF); pen.cloud(x + w * 0.6, y + h * 0.86, w * 0.34, 0xFFFFFF)
            pen.hotAir(x + w * 0.5, y + h * 0.34, h * 0.15, 0xF2A38C, 0xF7CFA0)
            pen.hotAir(x + w * 0.2, y + h * 0.3, h * 0.07, 0xF2C66D, 0xFFF1CC); pen.hotAir(x + w * 0.3, y + h * 0.56, h * 0.05, 0x9CC7A4, 0xD9EEDD)
            pen.kite(x + w * 0.82, y + h * 0.24, 14, 0xC9B6E4, 0xE2D8F0, 0x9DB3C2, tilt: 16)
            pen.bird(x + w * 0.66, y + h * 0.08, 8, 0x8FA7B5); pen.bird(x + w * 0.7, y + h * 0.04, 6, 0x8FA7B5); pen.sun(x + w * 0.1, y + h * 0.08, 14, 0xF2C66D)
        case .garden:
            pen.plant(x + w * 0.14, y + h, h * 0.5, 40, .bell, 0xA9C4EA); pen.plant(x + w * 0.3, y + h, h * 0.62, -14, .tulip, 0xEE9C86)
            pen.plant(x + w * 0.58, y + h, h * 0.82, 6, .round, 0xF4B6A6, leavesSwapped: true); pen.plant(x + w * 0.77, y + h, h * 0.58, 14, .daisy)
            pen.plant(x + w * 0.9, y + h, h * 0.46, 8, .tulip, 0xC9B6E4)
            pen.tuft(x + w * 0.22, y + h, 30); pen.tuft(x + w * 0.7, y + h, 26); pen.tuft(x + w * 0.97, y + h, 22)
            // On a leaf of the tall flower, and climbing the tulip's stem (the parents' ask: on the plants, not beside them).
            pen.ladybird(x + w * 0.58 + 2 - h * 0.0904, y + h * 0.468, 10, -148); pen.ladybird(x + w * 0.3 - 1.3, y + h * 0.814, 7, -95)
            pen.butterfly(x + w * 0.86, y + h * 0.16, 19, 18, 0xC9B6E4, 0xF4B6A6); pen.butterfly(x + w * 0.12, y + h * 0.2, 14, -24, 0xA6D3B8, 0xF2C66D)
        case .sea:
            // The boat sits in the waves.
            let waves = y + h * 0.4, size = min(w * 0.32, h * 0.31)
            pen.boat(x + w * 0.3, waves - size * 0.3 + size * 0.06, size, 0xE9A27B, 0xFFFFFF)
            pen.wave(KeepsakeArt.panel.minX, waves, KeepsakeArt.panel.width, 9, 0x8CC3C0, width: 4, step: 123)
            pen.wave(KeepsakeArt.panel.minX, waves + h * 0.08, KeepsakeArt.panel.width, 7, 0xB5D9D6, width: 4, step: 123)
            pen.fish(x + w * 0.22, y + h * 0.62, 16, 0xF2C66D, facingRight: true); pen.roundFish(x + w * 0.68, y + h * 0.68, 13, 0xF2A38C, 0xF7CFA0)
            pen.fish(x + w * 0.46, y + h * 0.78, 11, 0xF7CFA0)
            pen.ring(x + w * 0.8, y + h * 0.58, 6, 0x8CC3C0); pen.ring(x + w * 0.84, y + h * 0.54, 4, 0x8CC3C0)
            pen.seaweed(x + w * 0.06, y + h, h * 0.28, 0x7FB59F); pen.seaweed(x + w * 0.1, y + h, h * 0.18, 0x9CC7B4)
            pen.starfish(x + w * 0.32, y + h * 0.95, 16, 0xF2A38C, 15); pen.shell(x + w * 0.64, y + h * 0.97, 14, 0xF7CFA0, -10)
            pen.crab(x + w * 0.8, y + h * 0.93, 14, 0xE9A27B); pen.seaweed(x + w * 0.94, y + h, h * 0.24, 0x7FB59F)
        }
        return pen.marks
    }
}

/// Sizes the drawings share.
enum KeepsakeArt {
    /// The coloured part of the page, inside the thin white edge.
    static let panel = CGRect(x: 17, y: 17, width: 561, height: 808)
    static let panelCorner: CGFloat = 18
    /// The sparkle beside a first's title, on every theme.
    static var sparkle: [KeepsakeMark] {
        var pen = Pen()
        pen.twinkle(62, 66, 10, 0x745F4E)
        return pen.marks
    }
}

/// The marks, drawn as SwiftUI shapes in page points, clipped to the coloured part of the page.
struct KeepsakeDrawing: View {
    let marks: [KeepsakeMark]

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(marks.indices, id: \.self) { index in
                let mark = marks[index]
                let shape = FixedPath(path: mark.path)
                ZStack {
                    if let fill = mark.fill { shape.fill(Color(uiColor: UIColor(rgb: fill))) }
                    if let stroke = mark.stroke {
                        shape.stroke(Color(uiColor: UIColor(rgb: stroke)),
                                     style: StrokeStyle(lineWidth: mark.lineWidth, lineCap: .round, lineJoin: .round))
                    }
                }
                .opacity(mark.opacity)
            }
        }
        .frame(width: KeepsakeLayoutSize.width, height: KeepsakeLayoutSize.height, alignment: .topLeading)
        .clipShape(PanelShape())
        .accessibilityHidden(true)
    }
}

enum KeepsakeLayoutSize {
    static let width: CGFloat = 595
    static let height: CGFloat = 842
}

/// A path already in page points.
struct FixedPath: Shape {
    let path: Path
    func path(in rect: CGRect) -> Path { path }
}

/// The coloured part of the page, as a clip.
struct PanelShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path(roundedRect: KeepsakeArt.panel, cornerRadius: KeepsakeArt.panelCorner, style: .continuous)
    }
}

/// Builds the drawings (each a port of the mockup's own drawing, `round2.html`).
struct Pen {
    private(set) var marks: [KeepsakeMark] = []

    enum Flower { case round, daisy, tulip, bell }

    // MARK: Basic marks

    mutating func fill(_ path: Path, _ colour: UInt32, opacity: Double = 1) {
        marks.append(KeepsakeMark(path: path, fill: colour, opacity: opacity))
    }

    mutating func stroke(_ path: Path, _ colour: UInt32, _ width: CGFloat, opacity: Double = 1) {
        marks.append(KeepsakeMark(path: path, stroke: colour, lineWidth: width, opacity: opacity))
    }

    /// Marks drawn by `body`, turned by `degrees` around `x`, `y`.
    mutating func turned(_ degrees: CGFloat, around x: CGFloat, _ y: CGFloat, _ body: (inout Pen) -> Void) {
        var inner = Pen()
        body(&inner)
        let turn = CGAffineTransform(translationX: x, y: y).rotated(by: degrees * .pi / 180).translatedBy(x: -x, y: -y)
        marks += inner.marks.map { mark in
            var mark = mark
            mark.path = mark.path.applying(turn)
            return mark
        }
    }

    private static func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }

    private static func ellipse(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, turned degrees: CGFloat = 0) -> Path {
        let path = Path(ellipseIn: CGRect(x: x - rx, y: y - ry, width: 2 * rx, height: 2 * ry))
        guard degrees != 0 else { return path }
        return path.applying(CGAffineTransform(translationX: x, y: y).rotated(by: degrees * .pi / 180).translatedBy(x: -x, y: -y))
    }

    private static func line(_ points: [(CGFloat, CGFloat)]) -> Path {
        var path = Path()
        for (index, point) in points.enumerated() {
            if index == 0 { path.move(to: CGPoint(x: point.0, y: point.1)) } else { path.addLine(to: CGPoint(x: point.0, y: point.1)) }
        }
        return path
    }

    mutating func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: UInt32) { fill(Self.circle(x, y, r), c) }
    mutating func ring(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: UInt32) { stroke(Self.circle(x, y, r), c, 2) }

    // MARK: The sky

    /// The four-point sparkle (journal design D26), here also a star.
    mutating func twinkle(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ c: UInt32) {
        var path = Path()
        path.move(to: CGPoint(x: x, y: y - s))
        path.addQuadCurve(to: CGPoint(x: x + s, y: y), control: CGPoint(x: x + s * 0.18, y: y - s * 0.18))
        path.addQuadCurve(to: CGPoint(x: x, y: y + s), control: CGPoint(x: x + s * 0.18, y: y + s * 0.18))
        path.addQuadCurve(to: CGPoint(x: x - s, y: y), control: CGPoint(x: x - s * 0.18, y: y + s * 0.18))
        path.addQuadCurve(to: CGPoint(x: x, y: y - s), control: CGPoint(x: x - s * 0.18, y: y - s * 0.18))
        path.closeSubpath()
        fill(path, c)
    }

    /// A crescent: the left half of a circle, less the left half of a narrower oval, turned a
    /// little so it isn't so upright (the parents' ask, 30 Nov 2026).
    mutating func moon(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: UInt32) {
        let crescent = Self.circle(x, y, r)
            .subtracting(Self.ellipse(x, y, r * 0.68, r))
            .subtracting(Path(CGRect(x: x, y: y - r - 1, width: r + 1, height: 2 * r + 2)))
        turned(-14, around: x, y) { pen in pen.fill(crescent, c) }
    }

    /// Marks drawn by `body`, flipped left to right around `x`, so they face the other way.
    mutating func mirrored(around x: CGFloat, _ body: (inout Pen) -> Void) {
        var inner = Pen()
        body(&inner)
        let flip = CGAffineTransform(translationX: 2 * x, y: 0).scaledBy(x: -1, y: 1)
        marks += inner.marks.map { mark in
            var mark = mark
            mark.path = mark.path.applying(flip)
            return mark
        }
    }

    mutating func cloud(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ c: UInt32) {
        dot(x + w * 0.28, y, w * 0.2, c)
        dot(x + w * 0.52, y - w * 0.1, w * 0.25, c)
        dot(x + w * 0.76, y + w * 0.02, w * 0.18, c)
        fill(Path(roundedRect: CGRect(x: x + w * 0.08, y: y, width: w * 0.86, height: w * 0.2), cornerRadius: w * 0.1), c)
    }

    mutating func shootingStar(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ c: UInt32) {
        for (i, opacity) in [1.0, 0.6, 0.3].enumerated() {
            let f = CGFloat(i)
            stroke(Self.line([(x + s * (0.9 + f * 0.5), y - s * (0.5 + f * 0.3)), (x + s * (2.2 + f * 1.1), y - s * (1.2 + f * 0.65))]),
                   c, 2.2 - f * 0.5, opacity: opacity)
        }
        twinkle(x, y, s, c)
    }

    mutating func planet(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: UInt32, _ ringColour: UInt32) {
        dot(x, y, r, c)
        stroke(Self.ellipse(x, y, r * 1.75, r * 0.5, turned: -18), ringColour, max(1.6, r * 0.18))
    }

    mutating func sun(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: UInt32) {
        for i in 0..<10 {
            let t = CGFloat(i) * 36 * .pi / 180
            stroke(Self.line([(x + cos(t) * r * 1.3, y + sin(t) * r * 1.3), (x + cos(t) * r * 1.65, y + sin(t) * r * 1.65)]), c, 2.4)
        }
        dot(x, y, r, c)
    }

    mutating func hotAir(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: UInt32, _ stripe: UInt32) {
        func envelope(_ sx: CGFloat) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: x - r * sx, y: y))
            path.addQuadCurve(to: CGPoint(x: x, y: y - r * 1.3), control: CGPoint(x: x - r * sx, y: y - r * 1.3))
            path.addQuadCurve(to: CGPoint(x: x + r * sx, y: y), control: CGPoint(x: x + r * sx, y: y - r * 1.3))
            path.addQuadCurve(to: CGPoint(x: x + r * 0.3 * sx, y: y + r * 1.05), control: CGPoint(x: x + r * sx, y: y + r * 0.62))
            path.addLine(to: CGPoint(x: x - r * 0.3 * sx, y: y + r * 1.05))
            path.addQuadCurve(to: CGPoint(x: x - r * sx, y: y), control: CGPoint(x: x - r * sx, y: y + r * 0.62))
            path.closeSubpath()
            return path
        }
        stroke(Self.line([(x - r * 0.28, y + r * 1.05), (x - r * 0.22, y + r * 1.5)]), 0x8A6A55, 1.4)
        stroke(Self.line([(x + r * 0.28, y + r * 1.05), (x + r * 0.22, y + r * 1.5)]), 0x8A6A55, 1.4)
        fill(envelope(1), c)
        fill(envelope(0.42), stripe)
        fill(Path(roundedRect: CGRect(x: x - r * 0.28, y: y + r * 1.48, width: r * 0.56, height: r * 0.4), cornerRadius: r * 0.08), 0xC99A72)
    }

    /// A kite, leaning a little (`tilt`, the parents' ask, 30 Nov 2026).
    mutating func kite(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ c1: UInt32, _ c2: UInt32, _ tail: UInt32, tilt: CGFloat) {
        turned(tilt, around: x, y) { pen in pen.uprightKite(x, y, s, c1, c2, tail) }
    }

    private mutating func uprightKite(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ c1: UInt32, _ c2: UInt32, _ tail: UInt32) {
        var line = Path()
        let start = CGPoint(x: x, y: y + s * 1.2)
        let control = CGPoint(x: x - s * 0.6, y: start.y + s * 0.9)
        let middle = CGPoint(x: x + s * 0.1, y: start.y + s * 1.8)
        line.move(to: start)
        line.addQuadCurve(to: middle, control: control)
        line.addQuadCurve(to: CGPoint(x: middle.x - s * 0.2, y: middle.y + s * 1.6),
                          control: CGPoint(x: 2 * middle.x - control.x, y: 2 * middle.y - control.y))
        stroke(line, tail, 1.4)
        for f in [0.9, 1.8] as [CGFloat] {
            let by = y + s * (1.2 + f)
            fill(Self.line([(x - s * 0.3, by - s * 0.18), (x, by), (x - s * 0.3, by + s * 0.18)]), c1)
            fill(Self.line([(x + s * 0.3, by - s * 0.18), (x, by), (x + s * 0.3, by + s * 0.18)]), c1)
        }
        fill(Self.line([(x, y - s * 1.2), (x + s * 0.8, y), (x, y + s * 1.2), (x - s * 0.8, y)]), c1)
        fill(Self.line([(x, y - s * 1.2), (x + s * 0.8, y), (x, y)]), c2)
        fill(Self.line([(x, y), (x - s * 0.8, y), (x, y + s * 1.2)]), c2)
    }

    mutating func bird(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ c: UInt32) {
        var path = Path()
        path.move(to: CGPoint(x: x - s, y: y))
        path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x - s * 0.5, y: y - s * 0.6))
        path.addQuadCurve(to: CGPoint(x: x + s, y: y), control: CGPoint(x: x + s * 0.5, y: y - s * 0.6))
        stroke(path, c, 1.8)
    }

    // MARK: The garden

    mutating func leaf(_ x: CGFloat, _ y: CGFloat, _ l: CGFloat, _ degrees: CGFloat, _ c: UInt32, _ vein: UInt32) {
        let place = CGAffineTransform(translationX: x, y: y).rotated(by: degrees * .pi / 180)
        var shape = Path()
        shape.move(to: .zero)
        shape.addQuadCurve(to: CGPoint(x: l, y: 0), control: CGPoint(x: l * 0.5, y: -l * 0.34))
        shape.addQuadCurve(to: .zero, control: CGPoint(x: l * 0.5, y: l * 0.34))
        shape.closeSubpath()
        fill(shape.applying(place), c)
        stroke(Self.line([(l * 0.08, 0), (l * 0.82, 0)]).applying(place), vein, 1.4)
    }

    /// Five round petals and a middle.
    mutating func flower(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ petal: UInt32, _ middle: UInt32) {
        for i in 0..<5 {
            let t = CGFloat(i) * 2 * .pi / 5 - .pi / 2
            dot(x + cos(t) * r * 0.9, y + sin(t) * r * 0.9, r * 0.6, petal)
        }
        dot(x, y, r * 0.48, middle)
    }

    mutating func daisy(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        for i in 0..<11 {
            let degrees = CGFloat(i) * 360 / 11, t = degrees * .pi / 180
            let px = x + cos(t) * r * 0.6, py = y + sin(t) * r * 0.6
            let petal = Self.ellipse(px, py, r * 0.42, r * 0.15, turned: degrees)
            fill(petal, 0xFFFFFF)
            stroke(petal, 0xE4E9DC, 0.8)
        }
        dot(x, y, r * 0.3, 0xF2C66D)
    }

    mutating func tulip(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ c: UInt32) {
        var cup = Path()
        cup.move(to: CGPoint(x: x - s * 0.62, y: y - s * 0.55))
        cup.addLine(to: CGPoint(x: x - s * 0.3, y: y - s * 0.18))
        cup.addLine(to: CGPoint(x: x, y: y - s * 0.7))
        cup.addLine(to: CGPoint(x: x + s * 0.3, y: y - s * 0.18))
        cup.addLine(to: CGPoint(x: x + s * 0.62, y: y - s * 0.55))
        cup.addQuadCurve(to: CGPoint(x: x, y: y + s * 0.55), control: CGPoint(x: x + s * 0.7, y: y + s * 0.55))
        cup.addQuadCurve(to: CGPoint(x: x - s * 0.62, y: y - s * 0.55), control: CGPoint(x: x - s * 0.7, y: y + s * 0.55))
        cup.closeSubpath()
        fill(cup, c)
        var shine = Path()
        shine.move(to: CGPoint(x: x - s * 0.3, y: y - s * 0.18))
        shine.addLine(to: CGPoint(x: x, y: y - s * 0.7))
        shine.addLine(to: CGPoint(x: x + s * 0.1, y: y + s * 0.45))
        shine.addQuadCurve(to: CGPoint(x: x - s * 0.3, y: y - s * 0.18), control: CGPoint(x: x - s * 0.35, y: y + s * 0.4))
        shine.closeSubpath()
        fill(shine, 0xFFFFFF, opacity: 0.25)
    }

    mutating func bell(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ c: UInt32) {
        stroke(Self.line([(x, y - s * 0.5), (x, y)]), 0x7FA872, 1.4)
        var path = Path()
        path.move(to: CGPoint(x: x - s * 0.42, y: y))
        path.addQuadCurve(to: CGPoint(x: x - s * 0.72, y: y + s * 0.95), control: CGPoint(x: x - s * 0.5, y: y + s * 0.75))
        path.addLine(to: CGPoint(x: x + s * 0.72, y: y + s * 0.95))
        path.addQuadCurve(to: CGPoint(x: x + s * 0.42, y: y), control: CGPoint(x: x + s * 0.5, y: y + s * 0.75))
        path.addQuadCurve(to: CGPoint(x: x - s * 0.42, y: y), control: CGPoint(x: x, y: y - s * 0.32))
        path.closeSubpath()
        fill(path, c)
    }

    mutating func blade(_ x: CGFloat, _ y: CGFloat, _ h: CGFloat, _ lean: CGFloat, _ c: UInt32) {
        var path = Path()
        path.move(to: CGPoint(x: x - 3, y: y))
        path.addQuadCurve(to: CGPoint(x: x + lean, y: y - h), control: CGPoint(x: x + lean * 0.3, y: y - h * 0.6))
        path.addQuadCurve(to: CGPoint(x: x + 3, y: y), control: CGPoint(x: x + lean * 0.3 + 2, y: y - h * 0.55))
        path.closeSubpath()
        fill(path, c)
    }

    mutating func tuft(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat) {
        blade(x - 4, y, s, -s * 0.35, 0x9DBF8A)
        blade(x, y, s * 1.15, s * 0.05, 0x7FA872)
        blade(x + 4, y, s * 0.8, s * 0.4, 0xAFCBA1)
    }

    /// A whole plant (the parents' ask, 30 Nov 2026): a stem from the ground, leaves on it, and a
    /// flower of its own kind at the top.
    /// `leavesSwapped`: one high leaf, pointing left (a round flower with a neighbour close on its
    /// right, whose petals or leaves a right leaf would touch).
    mutating func plant(_ x: CGFloat, _ ground: CGFloat, _ h: CGFloat, _ lean: CGFloat, _ kind: Flower, _ c: UInt32 = 0xFFFFFF,
                        leavesSwapped: Bool = false) {
        func at(_ t: CGFloat) -> (CGFloat, CGFloat) { (x + lean * t * t, ground - h * t) }
        let (ax, ay) = at(0.34), (bx, by) = at(0.58), (tx, ty) = at(1)
        var stem = Path()
        stem.move(to: CGPoint(x: x, y: ground))
        stem.addQuadCurve(to: CGPoint(x: tx, y: ty), control: CGPoint(x: x, y: ground - h * 0.55))
        let stemWidth = max(2.2, h * 0.032)
        switch kind {
        case .tulip:
            blade(x - 2, ground, h * 0.62, -h * 0.22, 0x9DBF8A)
            blade(x + 2, ground, h * 0.5, h * 0.2, 0x7FA872)
            stroke(stem, 0x7FA872, stemWidth)
            tulip(tx, ty, h * 0.2, c)
        case .bell:
            // An arching stem with bells hanging from it.
            var arch = Path()
            arch.move(to: CGPoint(x: x, y: ground))
            arch.addQuadCurve(to: CGPoint(x: x + lean, y: ground - h * 0.78), control: CGPoint(x: x, y: ground - h * 1.08))
            stroke(arch, 0x7FA872, 2.2)
            blade(x, ground, h * 0.55, -h * 0.18, 0x9DBF8A)
            blade(x + 2, ground, h * 0.42, h * 0.12, 0x7FA872)
            for (i, (fx, fy)) in [(0.55, 0.95), (0.8, 0.88), (1.0, 0.78)].enumerated() {
                bell(x + lean * fx, ground - h * fy + 4, h * (0.15 - CGFloat(i) * 0.015), c)
            }
        case .daisy:
            stroke(stem, 0x7FA872, stemWidth)
            leaf(ax, ay, h * 0.24, -28, 0x7FA872, 0xAFCBA1)
            leaf(bx, by, h * 0.2, -155, 0x9DBF8A, 0xC9DDBD)
            daisy(tx, ty, h * 0.2)
        case .round:
            stroke(stem, 0x7FA872, stemWidth)
            if leavesSwapped {
                leaf(bx, by, h * 0.26, -148, 0x9DBF8A, 0xC9DDBD)
            } else {
                leaf(ax, ay, h * 0.3, -150, 0x9DBF8A, 0xC9DDBD)
                leaf(bx, by, h * 0.26, -32, 0x7FA872, 0xAFCBA1)
            }
            flower(tx, ty, h * 0.14, c, 0xF2D27A)
        }
    }

    /// A ladybird, each at its own angle (the parents' ask, 30 Nov 2026).
    mutating func ladybird(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ degrees: CGFloat) {
        turned(degrees, around: x, y) { pen in
            pen.dot(x + r * 0.95, y, r * 0.42, 0x3A2A1E)
            pen.dot(x, y, r, 0xE8826F)
            pen.stroke(Self.line([(x + r * 0.95, y), (x - r, y)]), 0x3A2A1E, 1.6)
            pen.dot(x - r * 0.35, y - r * 0.45, r * 0.17, 0x3A2A1E)
            pen.dot(x + r * 0.3, y - r * 0.5, r * 0.15, 0x3A2A1E)
            pen.dot(x - r * 0.3, y + r * 0.48, r * 0.15, 0x3A2A1E)
            pen.dot(x + r * 0.35, y + r * 0.45, r * 0.17, 0x3A2A1E)
        }
    }

    /// A butterfly (the parents' ask, 30 Nov 2026: wings in proportion, bulging the right way):
    /// two broad top wings bulging up and out, two smaller bottom wings bulging down and out, a
    /// slim body and curled feelers.
    mutating func butterfly(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ degrees: CGFloat, _ c1: UInt32, _ c2: UInt32) {
        turned(degrees, around: x, y) { pen in
            for k in [-1.0, 1.0] as [CGFloat] {
                var top = Path()
                top.move(to: CGPoint(x: x, y: y - s * 0.2))
                top.addCurve(to: CGPoint(x: x + k * s * 1.3, y: y - s * 0.75),
                             control1: CGPoint(x: x + k * s * 0.3, y: y - s * 1.3), control2: CGPoint(x: x + k * s * 1.4, y: y - s * 1.4))
                top.addCurve(to: CGPoint(x: x, y: y + s * 0.05),
                             control1: CGPoint(x: x + k * s * 1.25, y: y - s * 0.3), control2: CGPoint(x: x + k * s * 0.6, y: y + s * 0.05))
                top.closeSubpath()
                pen.fill(top, c1)
                var bottom = Path()
                bottom.move(to: CGPoint(x: x, y: y + s * 0.05))
                bottom.addCurve(to: CGPoint(x: x + k * s * 0.85, y: y + s * 0.85),
                                control1: CGPoint(x: x + k * s * 0.5, y: y + s * 0.05), control2: CGPoint(x: x + k * s, y: y + s * 0.35))
                bottom.addCurve(to: CGPoint(x: x, y: y + s * 0.3),
                                control1: CGPoint(x: x + k * s * 0.7, y: y + s * 1.2), control2: CGPoint(x: x + k * s * 0.15, y: y + s * 0.9))
                bottom.closeSubpath()
                pen.fill(bottom, c2)
                pen.fill(Self.circle(x + k * s * 0.85, y - s * 0.78, s * 0.16), 0xFFFFFF, opacity: 0.55)
                var feeler = Path()
                feeler.move(to: CGPoint(x: x + k * s * 0.04, y: y - s * 0.42))
                feeler.addQuadCurve(to: CGPoint(x: x + k * s * 0.45, y: y - s * 1.1), control: CGPoint(x: x + k * s * 0.2, y: y - s * 0.95))
                pen.stroke(feeler, 0x5A4636, 1.2)
                pen.dot(x + k * s * 0.45, y - s * 1.1, s * 0.07 + 0.6, 0x5A4636)
            }
            pen.fill(Self.ellipse(x, y + s * 0.15, s * 0.12, s * 0.62), 0x5A4636)
        }
    }

    // MARK: The sea

    /// Gentle waves, `w` wide, each rise or dip about `step` long.
    mutating func wave(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ height: CGFloat, _ c: UInt32, width: CGFloat = 3, step: CGFloat) {
        var path = Path()
        path.move(to: CGPoint(x: x, y: y))
        let count = max(2, Int((w / step).rounded()))
        let step = w / CGFloat(count)
        for i in 0..<count {
            let start = x + CGFloat(i) * step
            path.addQuadCurve(to: CGPoint(x: start + step, y: y), control: CGPoint(x: start + step / 2, y: y + (i.isMultiple(of: 2) ? -height : height)))
        }
        stroke(path, c, width)
    }

    mutating func boat(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ hull: UInt32, _ sail: UInt32) {
        stroke(Self.line([(x + s * 0.5, y - s * 0.06), (x + s * 0.5, y - s * 0.95)]), 0x8A6A55, 2.2)
        var main = Path()
        main.move(to: CGPoint(x: x + s * 0.54, y: y - s * 0.9))
        main.addQuadCurve(to: CGPoint(x: x + s * 0.9, y: y - s * 0.1), control: CGPoint(x: x + s * 0.95, y: y - s * 0.45))
        main.addLine(to: CGPoint(x: x + s * 0.54, y: y - s * 0.1))
        main.closeSubpath()
        fill(main, sail)
        fill(Self.line([(x + s * 0.46, y - s * 0.7), (x + s * 0.46, y - s * 0.1), (x + s * 0.14, y - s * 0.1)]), sail, opacity: 0.8)
        var body = Path()
        body.move(to: CGPoint(x: x, y: y))
        body.addLine(to: CGPoint(x: x + s, y: y))
        body.addQuadCurve(to: CGPoint(x: x + s * 0.72, y: y + s * 0.3), control: CGPoint(x: x + s * 0.9, y: y + s * 0.3))
        body.addLine(to: CGPoint(x: x + s * 0.28, y: y + s * 0.3))
        body.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x + s * 0.1, y: y + s * 0.3))
        body.closeSubpath()
        fill(body, hull)
    }

    /// A fish, facing left, or right with `facingRight` (fish swim both ways, the parents' ask).
    mutating func fish(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ c: UInt32, facingRight: Bool = false) {
        guard !facingRight else { return mirrored(around: x) { pen in pen.fish(x, y, s, c) } }
        var tail = Path()
        tail.move(to: CGPoint(x: x + s * 0.85, y: y))
        tail.addLine(to: CGPoint(x: x + s * 1.4, y: y - s * 0.42))
        tail.addQuadCurve(to: CGPoint(x: x + s * 1.4, y: y + s * 0.42), control: CGPoint(x: x + s * 1.28, y: y))
        tail.closeSubpath()
        fill(tail, c)
        fill(Self.ellipse(x, y, s, s * 0.58), c)
        dot(x - s * 0.48, y - s * 0.12, s * 0.1, 0x3A2A1E)
    }

    mutating func roundFish(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ c: UInt32, _ stripe: UInt32, facingRight: Bool = false) {
        guard !facingRight else { return mirrored(around: x) { pen in pen.roundFish(x, y, s, c, stripe) } }
        fill(Self.line([(x + s * 0.75, y), (x + s * 1.25, y - s * 0.5), (x + s * 1.25, y + s * 0.5)]), c)
        dot(x, y, s * 0.85, c)
        var band = Path()
        band.move(to: CGPoint(x: x + s * 0.15, y: y - s * 0.82))
        band.addQuadCurve(to: CGPoint(x: x + s * 0.15, y: y + s * 0.82), control: CGPoint(x: x + s * 0.4, y: y))
        stroke(band, stripe, s * 0.2)
        dot(x - s * 0.38, y - s * 0.2, s * 0.12, 0x3A2A1E)
    }

    mutating func starfish(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: UInt32, _ degrees: CGFloat) {
        var points: [(CGFloat, CGFloat)] = []
        for i in 0..<10 {
            let t = (degrees - 90 + CGFloat(i) * 36) * .pi / 180, length = i.isMultiple(of: 2) ? r : r * 0.42
            points.append((x + cos(t) * length, y + sin(t) * length))
        }
        var path = Self.line(points)
        path.closeSubpath()
        fill(path, c)
        stroke(path, c, r * 0.34)
    }

    mutating func shell(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ c: UInt32, _ degrees: CGFloat) {
        turned(degrees, around: x, y) { pen in
            var fan = Path()
            fan.move(to: CGPoint(x: x, y: y))
            fan.addLine(to: CGPoint(x: x - s, y: y - s * 0.8))
            fan.addQuadCurve(to: CGPoint(x: x + s, y: y - s * 0.8), control: CGPoint(x: x, y: y - s * 1.45))
            fan.closeSubpath()
            pen.fill(fan, c)
            for f in [-0.5, 0, 0.5] as [CGFloat] {
                pen.stroke(Self.line([(x, y - s * 0.1), (x + s * f * 1.2, y - s * 1.05)]), 0xFFFFFF, 1.3, opacity: 0.6)
            }
            pen.fill(Path(roundedRect: CGRect(x: x - s * 0.32, y: y - s * 0.08, width: s * 0.64, height: s * 0.2), cornerRadius: s * 0.08), c)
        }
    }

    mutating func crab(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ c: UInt32) {
        let legs: [((CGFloat, CGFloat), (CGFloat, CGFloat))] = [
            ((-0.8, 0.1), (-1.25, 0.45)), ((-0.7, 0.3), (-1.05, 0.75)), ((0.8, 0.1), (1.25, 0.45)), ((0.7, 0.3), (1.05, 0.75)),
            ((-0.5, -0.3), (-0.95, -0.9)), ((0.5, -0.3), (0.95, -0.9)), ((-0.25, -0.45), (-0.3, -0.85)), ((0.25, -0.45), (0.3, -0.85)),
        ]
        for (a, b) in legs {
            stroke(Self.line([(x + s * a.0, y + s * a.1), (x + s * b.0, y + s * b.1)]), c, 2)
        }
        dot(x - s * 1.02, y - s * 1.02, s * 0.3, c)
        dot(x + s * 1.02, y - s * 1.02, s * 0.3, c)
        fill(Self.ellipse(x, y, s * 0.9, s * 0.55), c)
        dot(x - s * 0.3, y - s * 0.9, s * 0.1, 0x3A2A1E)
        dot(x + s * 0.3, y - s * 0.9, s * 0.1, 0x3A2A1E)
    }

    mutating func seaweed(_ x: CGFloat, _ ground: CGFloat, _ h: CGFloat, _ c: UInt32) {
        var path = Path()
        let control = CGPoint(x: x - h * 0.12, y: ground - h * 0.25), middle = CGPoint(x: x, y: ground - h * 0.5)
        path.move(to: CGPoint(x: x, y: ground))
        path.addQuadCurve(to: middle, control: control)
        path.addQuadCurve(to: CGPoint(x: x, y: ground - h), control: CGPoint(x: 2 * middle.x - control.x, y: 2 * middle.y - control.y))
        stroke(path, c, max(3, h * 0.07))
    }
}
