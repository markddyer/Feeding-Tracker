import FeedingCore
import SwiftUI
import WidgetKit

/// The window bar on the watch, as on the phone (`DESIGN.md`, "Window bar"; the users' choices of
/// 21 Nov 2026): the wait after the feed in misty blue, the feeding window in coral, the stretch up
/// to the backup alarm in terracotta (striped while still to come, with a bell), each pale while
/// still to come and full once the time has passed it, and a needle at now. Its rules are the
/// phone's (`WindowSteps`, `Shared/WindowSteps.swift`). Used by the watch app and the watch face.
///
/// On a watch face that tints its pieces (rather than showing them in full colour), the parts are
/// shades of the face's colour instead: the passed parts in the accent, the rest faint.
struct WatchWindowTrack: View {
    let steps: WindowSteps
    let palette: WatchPalette
    var height: CGFloat = 12
    /// The bell inside the backup part, when the bar is tall enough for it.
    var bell = true
    /// Behind the needle's edge: the screen's colour.
    var edge: Color = .black
    @Environment(\.widgetRenderingMode) private var renderingMode

    static let gap: CGFloat = 2
    /// The narrowest a part gets, so the backup's short stretch stays visible.
    static let minimumPart: CGFloat = 20

    /// How far the needle stands out over and under the bar.
    var overhang: CGFloat { max(3, (height * 0.35).rounded()) }

    private var fullColour: Bool { renderingMode == .fullColor }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let frames = steps.frames(width: width, gap: Self.gap, minimum: Self.minimumPart)
            ZStack(alignment: .topLeading) {
                ForEach(Array(frames.enumerated()), id: \.element.part.kind) { index, frame in
                    let kind = frame.part.kind
                    let first = index == 0, last = index == frames.count - 1
                    let outer = height / 2, inner = min(4, height / 3)
                    let shape = UnevenRoundedRectangle(topLeadingRadius: first ? outer : inner,
                                                       bottomLeadingRadius: first ? outer : inner,
                                                       bottomTrailingRadius: last ? outer : inner,
                                                       topTrailingRadius: last ? outer : inner)
                    let filled = steps.filled(frame.part)
                    ZStack(alignment: .leading) {
                        empty(kind)
                        full(kind).frame(width: frame.width * filled)
                        if bell, kind == .backup, height >= 10 {
                            Image(systemName: "bell.fill")
                                .font(.system(size: height * 0.62, weight: .semibold))
                                .foregroundStyle(filled > 0.5 ? (fullColour ? palette.onBackup : .black) : palette.text)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(width: frame.width, height: height)
                    .clipShape(shape)
                    .offset(x: frame.x)
                }
                needle(at: steps.nowX(width: width, gap: Self.gap, minimum: Self.minimumPart), width: width)
            }
        }
        .frame(height: height)
        .padding(.vertical, overhang)
        .accessibilityHidden(true)
    }

    /// A part still to come.
    @ViewBuilder
    private func empty(_ kind: WindowSteps.PartKind) -> some View {
        if fullColour {
            switch kind {
            case .sinceFeed: palette.waitTint
            case .window: palette.window
            case .backup: WatchStripes(base: palette.backupTint, stripe: palette.backupStripe)
            }
        } else {
            switch kind {
            case .backup: WatchStripes(base: Color.white.opacity(0.12), stripe: Color.white.opacity(0.3))
            default: Color.white.opacity(0.22)
            }
        }
    }

    /// A part the time has passed.
    @ViewBuilder
    private func full(_ kind: WindowSteps.PartKind) -> some View {
        if fullColour {
            switch kind {
            case .sinceFeed: palette.wait
            case .window: palette.primary
            case .backup: palette.backup
            }
        } else {
            switch kind {
            case .sinceFeed: Color.white.opacity(0.55)
            case .window: Color.white.widgetAccentable()
            case .backup: Color.white.opacity(0.75).widgetAccentable()
            }
        }
    }

    /// The needle at now: a line in the text colour, taller than the bar, with a thin edge in the
    /// screen's colour so it shows on every part. Kept inside the bar's ends.
    private func needle(at x: CGFloat, width: CGFloat) -> some View {
        let line: CGFloat = height >= 10 ? 3 : 2.5, rim: CGFloat = 1.5
        let centre = min(max(x, line / 2 + 1), width - line / 2 - 1)
        return RoundedRectangle(cornerRadius: line / 2)
            .fill(fullColour ? palette.text : .white)
            .frame(width: line, height: height + 2 * (overhang - rim))
            .padding(rim)
            .background(fullColour ? edge : .clear, in: RoundedRectangle(cornerRadius: line / 2 + rim))
            .offset(x: centre - line / 2 - rim, y: -overhang)
    }

    /// How far round the ring now is: the whole bar's length, from the feed to the backup alarm.
    static func ringProgress(_ steps: WindowSteps) -> Double {
        guard let total = steps.parts.last?.to, total > 0 else { return 0 }
        return min(1, max(0, steps.elapsed / total))
    }
}

/// The watch face's "Last feed" colours (Parent A's choices A and A, 29 Nov 2026,
/// `designs/watch-face-colours-20261129/round1.html` in the gstack design folder), drawn Apple's
/// way: the whole band from the feed to the backup alarm always shows, its parts split by sharp
/// edges and a thin gap (Parent A, 30 Nov 2026), with a dot at now. Bright forms of the bar's three meanings: sky blue for the wait, coral for
/// the feeding window, hot terracotta up to the backup alarm; no green and no red (`DESIGN.md`,
/// "Window bar"). At night the same colours at 80%, not the app's night colours: the watch dims
/// its face by itself. Full-colour faces only; a tinted face keeps the face's own colour.
enum WatchFaceColours {
    /// Night's share of the day colours' brightness.
    static let nightBrightness = 0.8

    static func colour(_ kind: WindowSteps.PartKind, look: Look) -> Color {
        let hex: UInt32 = switch kind {
        case .sinceFeed: 0x4FC3F7
        case .window: 0xFF8E6E
        case .backup: 0xFF5A36
        }
        let k = look == .night ? nightBrightness : 1
        return Color(red: Double((hex >> 16) & 0xFF) / 255 * k, green: Double((hex >> 8) & 0xFF) / 255 * k,
                     blue: Double(hex & 0xFF) / 255 * k)
    }

    /// The ring's and the corner's colours from the feed (0) to the band's end (1): each part in
    /// its colour with sharp edges, and a thin gap in the face's black between parts, so the three
    /// parts read apart as they did before (Parent A, 30 Nov 2026: the blend of 29 Nov ran them
    /// together). `gap` is a share of the whole band.
    static func gradient(_ steps: WindowSteps, look: Look, gap: Double = 0.014) -> Gradient {
        let parts = steps.parts
        guard let total = parts.last?.to, total > 0 else { return Gradient(colors: [colour(.window, look: look)]) }
        var stops: [Gradient.Stop] = []
        for (index, part) in parts.enumerated() {
            let from = part.from / total, to = part.to / total
            // Half a gap off each inner end, never more than a quarter of the part.
            let trim = min(gap / 2, (to - from) / 4)
            let start = index == 0 ? 0 : from + trim
            let end = index == parts.count - 1 ? 1 : to - trim
            let colour = colour(part.kind, look: look)
            if index > 0 { stops.append(.init(color: .black, location: start)) }
            stops.append(.init(color: colour, location: start))
            stops.append(.init(color: colour, location: end))
            if index < parts.count - 1 { stops.append(.init(color: .black, location: end)) }
        }
        return Gradient(stops: stops)
    }

    /// The dot's colour: the part now is in.
    static func now(_ steps: WindowSteps, look: Look) -> Color {
        colour(steps.currentPart ?? .window, look: look)
    }

    /// The times at the band's two ends, as on Apple's gauges: the feed's start, and the backup
    /// alarm's time (nothing with alerts off: the window never closes, so its end has no time).
    static func ends(_ steps: WindowSteps, clock: (Date) -> String) -> (start: String, end: String) {
        (clock(steps.lastFeed), steps.backupAt.map(clock) ?? "")
    }
}

/// The big watch face piece's band (`WatchFaceColours`): the whole band in its three parts, 2 pt
/// apart with the bar's shapes (round outer ends, small inner corners; a short part never narrower
/// than the bar allows), each in its bright colour, and a dot at now, edged in black so it shows
/// on every colour.
struct WatchFaceBand: View {
    let steps: WindowSteps
    let look: Look
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let dot = height + 6
            let frames = steps.frames(width: width, gap: WatchWindowTrack.gap, minimum: WatchWindowTrack.minimumPart)
            let nowX = steps.nowX(width: width, gap: WatchWindowTrack.gap, minimum: WatchWindowTrack.minimumPart)
            let x = min(max(nowX, dot / 2), width - dot / 2)
            ZStack(alignment: .leading) {
                ForEach(Array(frames.enumerated()), id: \.element.part.kind) { index, frame in
                    let first = index == 0, last = index == frames.count - 1
                    let outer = height / 2, inner = min(3, height / 3)
                    UnevenRoundedRectangle(topLeadingRadius: first ? outer : inner,
                                           bottomLeadingRadius: first ? outer : inner,
                                           bottomTrailingRadius: last ? outer : inner,
                                           topTrailingRadius: last ? outer : inner)
                        .fill(WatchFaceColours.colour(frame.part.kind, look: look))
                        .frame(width: frame.width, height: height)
                        .offset(x: frame.x)
                }
                Circle()
                    .fill(WatchFaceColours.now(steps, look: look))
                    .frame(width: dot, height: dot)
                    .padding(2)
                    .background(.black, in: Circle())
                    .offset(x: x - dot / 2 - 2)
            }
            .frame(height: dot + 4)
        }
        .frame(height: height + 10)
        .accessibilityHidden(true)
    }
}

/// The backup's stretch still to come: stripes on a base.
struct WatchStripes: View {
    let base: Color
    let stripe: Color

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base))
            var x = -size.height
            while x < size.width + size.height {
                var line = Path()
                line.move(to: CGPoint(x: x, y: size.height))
                line.addLine(to: CGPoint(x: x + size.height, y: 0))
                context.stroke(line, with: .color(stripe), lineWidth: 2)
                x += 5
            }
        }
    }
}

extension WatchState {
    /// The window bar's facts now, once there is a feed (`WindowSteps`, shared with the phone).
    func windowSteps(at now: Date) -> WindowSteps? {
        feedWindow.map { WindowSteps(window: $0, settings: window, now: now) }
    }

    /// A time on the household's clock, for the bar's words.
    func clock(_ date: Date) -> String {
        GlanceText.clock(date, timeZoneID: timeZoneID)
    }
}
