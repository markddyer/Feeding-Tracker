import FeedingCore
import SwiftUI

// Live pumping on the watch (`docs/planning/20-live-pumping.md`, PU4), shown when the phone
// understands it (`WatchCapability.runningPump`): Pumping asks Left, Right or Both and starts the
// pump then; while it runs, its time, the side, Finish (each side's amount on the Digital Crown)
// and Stop · discard. "Earlier" keeps the screen for a pump already over.

/// The pump colour (the phone's `Theme.pump`), for the side being pumped.
enum WatchPumpColour {
    static func of(_ look: Look) -> Color {
        look == .night ? Color(red: 0x3D / 255, green: 0x7A / 255, blue: 0x60 / 255)
                       : Color(red: 0x4F / 255, green: 0xB5 / 255, blue: 0x8C / 255)
    }
}

/// Pumping: start one now on a side, or log one already over.
struct WatchStartPumpScreen: View {
    let start: (PumpSide) -> Void
    let earlier: () -> Void
    let cancel: () -> Void
    @Environment(\.watchLook) private var look

    var body: some View {
        WatchPageFrame(label: "Start pumping") { metrics in
            let palette = WatchPalette.of(look)
            Spacer(minLength: 2)
            WatchTileRow(metrics: metrics) {
                WatchTile(title: "Left", metrics: metrics) {
                    Image(systemName: "circle.lefthalf.filled")
                } action: { start(.left) }
                .accessibilityLabel("Start pumping, left")
                WatchTile(title: "Right", metrics: metrics) {
                    Image(systemName: "circle.righthalf.filled")
                } action: { start(.right) }
                .accessibilityLabel("Start pumping, right")
                WatchTile(title: "Both", metrics: metrics) {
                    DropsShape().fill(palette.textMuted).frame(width: 15, height: 15)
                } action: { start(.both) }
                .accessibilityLabel("Start pumping, both sides")
            }
            Spacer(minLength: 2)
            HStack(spacing: metrics.gap) {
                WatchBigButton(title: "Earlier", prominent: false, compact: true, action: earlier)
                    .accessibilityLabel("Log a pump already over")
                WatchBigButton(title: "Not now", prominent: false, compact: true, action: cancel)
            }
        }
    }
}

/// This parent's pump running: its time with Finish beside it, Left, Right and Both, and Stop ·
/// discard under them.
struct WatchRunningPumpPage: View {
    let state: WatchState
    let pump: WatchPump
    let changeSide: (PumpSide) -> Void
    let finish: () -> Void
    let discard: () -> Void
    let close: () -> Void
    @State private var discarding = false
    @Environment(\.watchLook) private var look

    var body: some View {
        WatchPageFrame(label: "Pumping") { metrics in
            let palette = WatchPalette.of(look)
            WatchHero {
                VStack(alignment: .leading, spacing: 0) {
                    Text(timerInterval: pump.startedAt...Date.distantFuture, countsDown: false)
                        .watchText(.mainTime)
                        .foregroundStyle(palette.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text("started \(state.clock(pump.startedAt))")
                        .watchText(.note)
                        .foregroundStyle(palette.textMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            } button: {
                WatchRoundButton(title: "Finish", metrics: metrics, systemImage: "stopwatch") { finish() }
                    .accessibilityLabel("Finish pumping")
            }
            Spacer(minLength: 3)
            WatchTileRow(metrics: metrics) {
                ForEach(PumpSide.allCases, id: \.self) { side in
                    let title = side == .left ? "Left" : side == .right ? "Right" : "Both"
                    WatchTile(title: title, metrics: metrics, selected: pump.side == side, selectedColour: WatchPumpColour.of(look)) {
                        if side == .both {
                            DropsShape().fill(pump.side == side ? palette.text : palette.textMuted).frame(width: 15, height: 15)
                        } else {
                            Image(systemName: side == .left ? "circle.lefthalf.filled" : "circle.righthalf.filled")
                        }
                    } action: {
                        guard pump.side != side else { return }
                        changeSide(side)
                    }
                    .accessibilityLabel(title)
                    .accessibilityAddTraits(pump.side == side ? .isSelected : [])
                }
            }
            Spacer(minLength: 3)
            HStack(spacing: metrics.gap) {
                // For a pump started by mistake: asks first, as on the phone.
                WatchBigButton(title: "Stop · discard", prominent: false, compact: true) { discarding = true }
                    .accessibilityLabel("Stop and discard this pump")
                WatchBigButton(title: "Back", prominent: false, compact: true, action: close)
                    .frame(maxWidth: metrics.tileWidth)
            }
        }
        .confirmationDialog("Remove this pump?", isPresented: $discarding, titleVisibility: .visible) {
            Button("Remove pump", role: .destructive, action: discard)
        } message: {
            Text("It will not be logged. To end a real pump, tap Finish.")
        }
    }
}

/// Finish: each side's amount on the Digital Crown, Left then Right for Both. "Later" leaves a
/// side's amount out, to add on the phone.
struct WatchFinishPumpScreen: View {
    let side: PumpSide
    let start: (left: Int, right: Int)
    let done: (Int?, Int?) -> Void
    @State private var left: Int? = Self.sampleRight ? 50 : nil
    @State private var askingRight = Self.sampleRight

    /// `-watchScreen pumpFinishRight` (Feeding Dev only): the right side's screen, after 50 ml on
    /// the left. The real app has no made-up screens (Codex's review, 18 Dec 2026, 1).
    private static var sampleRight: Bool {
        #if FEEDING_DEV
        WatchSamples.screen == "pumpFinishRight"
        #else
        false
        #endif
    }

    var body: some View {
        let current = side == .right || askingRight ? "Right" : "Left"
        // The right side's screen adds the left side's amount, as the phone's Finish does; a left
        // side left for later adds nothing. Its line is short, so the total fits in two lines at
        // the largest text on 42 mm (Codex's review, 18 Dec 2026, 3 and 5).
        WatchAmountPicker(title: askingRight ? "Right side" : side == .both ? "\(current): how much?" : "How much?",
                          start: side == .right || askingRight ? start.right : start.left,
                          noneTitle: "Later", noneSpoken: "Later, with no amount", showsBottle: false,
                          adding: askingRight ? left ?? 0 : nil) { ml in
            switch side {
            case .left: done(ml, nil)
            case .right: done(nil, ml)
            case .both:
                if askingRight { done(left, ml) } else {
                    left = ml
                    askingRight = true
                }
            }
        }
        .id("\(side)-\(askingRight)")
        // The side changed on the iPhone while this was open: start again with the new side, so
        // no amount goes to the wrong side (Codex's review, 18 Dec 2026, 2).
        .onChange(of: side) {
            left = nil
            askingRight = false
        }
    }
}

/// The pump this screen showed was finished or removed on the iPhone meanwhile.
struct WatchPumpGoneScreen: View {
    let done: () -> Void
    @Environment(\.watchLook) private var look

    var body: some View {
        WatchPageFrame(label: "Pumping") { metrics in
            let palette = WatchPalette.of(look)
            Spacer(minLength: 2)
            Text("This pump was finished on the iPhone.")
                .watchText(.note)
                .foregroundStyle(palette.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 2)
            WatchBigButton(title: "Done", prominent: false, compact: true, action: done)
        }
    }
}
