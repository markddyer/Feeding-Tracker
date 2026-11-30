import FeedingCore
import SwiftUI
import WidgetKit

/// The watch face pieces (plan v1, Phase 2: "plus a complication"). They read what the watch app
/// last heard from the phone (`WatchFile`); the watch app reloads them when that changes. Tapping
/// one opens Feeding. The watch face draws them in its own colours.
@main
struct FeedingWatchWidgets: WidgetBundle {
    var body: some Widget {
        WatchLastFeedWidget()
        WatchStartWidget()
        WatchSleepWidget()
        WatchNappyWidget()
    }
}

struct WatchEntry: TimelineEntry {
    let date: Date
    let glance: FeedGlance?
    /// The side being fed now, during a feed.
    var side: BreastSide?
    /// What the watch app last heard, for the window bar's parts and words and the look.
    var state: WatchState?
}

/// One entry a minute for two hours, then one every five minutes up to six hours, as on the
/// iPhone's Lock Screen.
struct WatchProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchEntry {
        let now = Date()
        let state = WatchState(madeAt: now, setUp: true, lastFeedStart: now.addingTimeInterval(-6000))
        return WatchEntry(date: now, glance: state.glance, state: state)
    }

    func getSnapshot(in context: Context, completion: @escaping (WatchEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : read(now: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchEntry>) -> Void) {
        let now = Date()
        let read = read(now: now)
        let start = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 60).rounded(.down) * 60)
        let offsets = Array(stride(from: 0, to: 120, by: 1)) + Array(stride(from: 120, through: 360, by: 5))
        let entries = offsets.map {
            WatchEntry(date: start.addingTimeInterval(Double($0) * 60), glance: read.glance, side: read.side, state: read.state)
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private func read(now: Date) -> WatchEntry {
        let state = WatchFile.load().shown
        return WatchEntry(date: now, glance: state?.glance, side: state?.running?.side, state: state)
    }
}

// MARK: - Last feed

struct WatchLastFeedWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WatchLastFeed", provider: WatchProvider()) { entry in
            WatchLastFeedView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Last feed")
        .description("The time since the last feed started, or the feed running now.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

/// The same facts and words as the iPhone's Lock Screen widget (`DESIGN.md`, "Outside the app").
struct WatchLastFeedView: View {
    let entry: WatchEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    /// The ring and the corner's band in the watch face's colours on a full-colour face
    /// (`WatchFaceColours`, 29 Nov 2026); the face's own colour otherwise.
    private func ring(_ steps: WindowSteps?) -> AnyShapeStyle {
        guard renderingMode == .fullColor, let steps, let state = entry.state else { return AnyShapeStyle(.tint) }
        return AnyShapeStyle(WatchFaceColours.gradient(steps, look: state.look(at: entry.date)))
    }

    /// A time at one end of the corner's band, in that end's colour on a full-colour face.
    private func endLabel(_ text: String, _ kind: WindowSteps.PartKind?) -> some View {
        let look = entry.state?.look(at: entry.date) ?? .day
        return Text(text)
            .foregroundStyle(renderingMode == .fullColor && kind != nil
                             ? AnyShapeStyle(WatchFaceColours.colour(kind ?? .window, look: look)) : AnyShapeStyle(.primary))
    }

    var body: some View {
        if let glance = entry.glance {
            content(glance)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken(glance))
        } else {
            notReady
        }
    }

    @ViewBuilder
    private func content(_ glance: FeedGlance) -> some View {
        let now = entry.date
        let running = glance.runningSince.map { now.timeIntervalSince($0) }
        let since = glance.lastFeedStart.map { now.timeIntervalSince($0) }
        switch family {
        case .accessoryCircular:
            let steps = running == nil ? entry.state?.windowSteps(at: now) : nil
            Gauge(value: steps.map(WatchWindowTrack.ringProgress) ?? (running == nil ? glance.windowProgress(at: now) : 1)) {
                Image(systemName: running == nil ? "waterbottle" : "stopwatch")
            } currentValueLabel: {
                Text(GlanceText.compactElapsed(running ?? since ?? 0))
                    .font(.system(.body, design: .rounded).monospacedDigit())
                    .minimumScaleFactor(0.6)
            }
            .gaugeStyle(.accessoryCircular)
            .tint(ring(steps))
            .widgetAccentable()
        case .accessoryCorner:
            Text(GlanceText.compactElapsed(running ?? since ?? 0))
                .font(.system(.title3, design: .rounded).monospacedDigit())
                .widgetCurvesContent()
                .widgetLabel {
                    if running != nil {
                        Text("Feed running")
                    } else if let state = entry.state, let steps = state.windowSteps(at: now) {
                        // Apple's way (29 Nov 2026): the whole band with a dot at now, the feed's
                        // time at one end and the backup alarm's at the other.
                        let ends = WatchFaceColours.ends(steps, clock: state.clock)
                        Gauge(value: WatchWindowTrack.ringProgress(steps)) {
                            Text("Last feed")
                        } currentValueLabel: {
                            Text(GlanceText.compactElapsed(since ?? 0))
                        } minimumValueLabel: {
                            endLabel(ends.start, steps.parts.first?.kind)
                        } maximumValueLabel: {
                            endLabel(ends.end, steps.parts.last?.kind)
                        }
                        .gaugeStyle(.accessoryLinear)
                        .tint(ring(steps))
                    } else {
                        Gauge(value: glance.windowProgress(at: now)) { Text("Last feed") }
                    }
                }
                .widgetAccentable()
        case .accessoryInline:
            if let running {
                Text("Feed running \(GlanceText.elapsed(running))")
            } else if let since {
                Text("Last feed \(GlanceText.elapsed(since)) ago")
            } else {
                Text("No feeds yet")
            }
        default:
            rectangular(glance, running: running, since: since)
        }
    }

    private func rectangular(_ glance: FeedGlance, running: TimeInterval?, since: TimeInterval?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let running, let start = glance.runningSince {
                Text("Feed running \(GlanceText.elapsed(running))")
                    .font(.system(.headline, design: .rounded).monospacedDigit())
                    .widgetAccentable()
                let side = entry.side.map { $0 == .left ? " · Left" : " · Right" } ?? ""
                Text("Started \(GlanceText.clock(start, timeZoneID: glance.timeZoneID))\(side)")
                    .font(.system(.body, design: .rounded).monospacedDigit())
            } else if let since {
                Text("Last feed \(GlanceText.elapsed(since)) ago")
                    .font(.system(.headline, design: .rounded).monospacedDigit())
                    .widgetAccentable()
                if let state = entry.state, let steps = state.windowSteps(at: entry.date) {
                    // The phone's words and bar (the users' choices of 21 Nov 2026): where now is,
                    // then the three coloured parts with the needle at now.
                    let look = state.look(at: entry.date)
                    let palette = WatchPalette.of(look)
                    Text(steps.line(state.clock).main)
                        .font(.system(.body, design: .rounded).monospacedDigit())
                        .foregroundStyle(renderingMode == .fullColor ? palette.text : .white)
                    // A full-colour face: the bright band with a dot at now (29 Nov 2026). A tinted
                    // face keeps the bar in the face's colour.
                    if renderingMode == .fullColor {
                        WatchFaceBand(steps: steps, look: look)
                    } else {
                        WatchWindowTrack(steps: steps, palette: palette, height: 8, bell: false)
                    }
                } else if let opens = glance.windowOpens {
                    Text("Window opens \(GlanceText.clock(opens, timeZoneID: glance.timeZoneID))")
                        .font(.system(.body, design: .rounded).monospacedDigit())
                }
            } else {
                Text("No feeds logged yet").font(.system(.headline, design: .rounded))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    /// Before the watch has heard from the phone.
    private var notReady: some View {
        Group {
            switch family {
            case .accessoryInline:
                Text("Little Log")
            case .accessoryRectangular:
                Text("Open Little Log on your iPhone").font(.system(.body, design: .rounded))
            default:
                ZStack {
                    AccessoryWidgetBackground()
                    BottleShape().frame(width: 22, height: 22)
                }
            }
        }
        .accessibilityLabel("Little Log")
    }

    private func spoken(_ glance: FeedGlance) -> String {
        let now = entry.date
        if let start = glance.runningSince {
            return "Feed running \(GlanceText.spokenElapsed(now.timeIntervalSince(start)))"
        }
        guard let last = glance.lastFeedStart else { return "No feeds logged yet" }
        let window = entry.state.flatMap { state in state.windowSteps(at: now).map { " " + $0.spoken(state.clock) } }
            ?? glance.windowOpens.map { ". Feeding window opens at \(GlanceText.clock($0, timeZoneID: glance.timeZoneID))." } ?? ""
        return "Last feed \(GlanceText.spokenElapsed(now.timeIntervalSince(last))) ago.\(window)"
    }
}

// MARK: - Start feed

/// Start feed on the watch face (the user's choices of 16 Nov 2026). With no feed running, a tap
/// opens Feeding on its question: "Formula or expressed?" on a bottle-only watch, and the feed
/// starts from the tap; on any other watch the feed starts at once, as Start feed in the app does.
/// While this parent's feed runs, it shows a stopwatch and the feed's timer, and a tap finishes the
/// feed and asks for the bottle's amount. While the other parent's feed runs, it shows their timer
/// and a tap only opens the app (`WatchFaceButton`). A watch face piece can only open its app, so
/// the question and the finish happen in the app.
struct WatchStartWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WatchStart", provider: FaceButtonProvider()) { entry in
            WatchStartView(button: entry.button, look: entry.look)
                .widgetURL(entry.link)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Start feed")
        .description("Starts a feed, then shows its timer. Tap it again to finish your feed.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner])
    }
}

struct WatchStartView: View {
    let button: WatchFaceButton
    var look: Look = .night
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    /// Coral on a full-colour face (the app's Start feed button); the face's colour otherwise.
    private var coral: AnyShapeStyle {
        renderingMode == .fullColor ? AnyShapeStyle(WatchPalette.of(look).primary) : AnyShapeStyle(.primary)
    }

    var body: some View {
        Group {
            switch button {
            case .finish(_, let since), .others(_, let since, _):
                running(since: since)
            case .start, .notReady:
                start
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    @ViewBuilder
    private var start: some View {
        if family == .accessoryCorner {
            BottleShape()
                .fill(coral)
                .frame(width: 24, height: 24)
                .widgetAccentable()
                .widgetLabel("Start feed")
        } else {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 1) {
                    BottleShape().fill(coral).frame(width: 20, height: 20).widgetAccentable()
                    Text("Start").font(.system(size: 11, weight: .semibold, design: .rounded))
                }
            }
        }
    }

    /// A stopwatch and the feed's timer, which the watch keeps running by itself.
    @ViewBuilder
    private func running(since: Date) -> some View {
        if family == .accessoryCorner {
            Image(systemName: "stopwatch")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(coral)
                .widgetAccentable()
                .widgetLabel {
                    Text(since, style: .timer)
                        .monospacedDigit()
                }
        } else {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: "stopwatch")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(coral)
                        .widgetAccentable()
                    Text(since, style: .timer)
                        .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 4)
                }
            }
        }
    }

    private var spoken: String {
        switch button {
        case .finish: "Your feed is running. Finish feed"
        case .others(_, _, let name): "\(name)'s feed is running"
        case .start, .notReady: "Start feed"
        }
    }
}

/// What the watch app last heard: one entry, as the timer runs by itself. The watch app reloads
/// it whenever a feed starts or finishes (`PhoneLink`).
struct FaceButtonProvider: TimelineProvider {
    struct Entry: TimelineEntry {
        let date: Date
        let button: WatchFaceButton
        var look: Look = .night

        /// Where a tap goes: Start feed, this parent's Finish, or the app on the other parent's feed.
        var link: URL? {
            switch button {
            case .finish(let feedID, _): WatchLinks.finishFeed(feedID)
            case .others: WatchLinks.showFeed
            case .start, .notReady: WatchLinks.startFeed
            }
        }
    }

    func placeholder(in context: Context) -> Entry { Entry(date: Date(), button: .start) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : read())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [read()], policy: .never))
    }

    private func read() -> Entry {
        let shown = WatchFile.load().shown
        return Entry(date: Date(), button: shown?.faceButton ?? .notReady, look: shown?.look(at: Date()) ?? .night)
    }
}
