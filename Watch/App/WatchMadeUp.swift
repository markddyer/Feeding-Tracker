import FeedingCore
import SwiftUI

/// A bottle's amounts on the watch, as on the phone (`docs/planning/18-feeds-per-kilo.md`, FP5 and
/// FP8 B): "How much made up?" on the Digital Crown with Next, then "Any left?": "All gone" (the
/// main button, with the amount) or "Some left", which opens "How much left?" (up to what was
/// made up) with Save. Nothing is sent until one of those, so a bottle never gets one amount
/// without the other. Only with a phone that lists `bottleAmounts`; otherwise the watch asks the
/// amount taken, as before. `known`: the made-up amount given when the feed started
/// (`21-made-up-at-start.md`, MU2 A): the flow opens at "Any left?", and Back still changes it.
struct WatchMadeUpFlow: View {
    let milk: MilkKind
    let start: Int
    var noneTitle = "Done"
    /// The made-up amount and what was left, or nil and nil for no amount.
    let done: (_ madeUp: Int?, _ left: Int?) -> Void
    @State private var madeUp: Int?
    @State private var someLeft = false

    init(milk: MilkKind, start: Int, known: Int? = nil, noneTitle: String = "Done",
         done: @escaping (_ madeUp: Int?, _ left: Int?) -> Void) {
        self.milk = milk
        self.start = start
        self.noneTitle = noneTitle
        self.done = done
        _madeUp = State(initialValue: known)
        #if FEEDING_DEV
        // `-sampleWatch amount -watchScreen anyLeft` (or `someLeft`): the second and third screens.
        if WatchSamples.screen == "anyLeft" || WatchSamples.screen == "someLeft" { _madeUp = State(initialValue: start) }
        if WatchSamples.screen == "someLeft" { _someLeft = State(initialValue: true) }
        #endif
    }

    var body: some View {
        if let madeUp {
            if someLeft {
                WatchAmountPicker(title: "How much left?", start: min(30, madeUp), noneTitle: "Back", upTo: madeUp,
                                  noneSpoken: "Back to any left") { left in
                    if let left { done(madeUp, left) } else { someLeft = false }
                }
                .id("left")
            } else {
                WatchAnyLeftScreen(madeUp: madeUp) { answer in
                    switch answer {
                    case .allGone: done(madeUp, 0)
                    case .someLeft: someLeft = true
                    case .back: self.madeUp = nil
                    }
                }
            }
        } else {
            WatchAmountPicker(title: "How much \(milk == .formula ? "formula" : "expressed milk") made up?", start: start,
                              noneTitle: noneTitle, saveTitle: "Next") { ml in
                if let ml { madeUp = ml } else { done(nil, nil) }
            }
            .id("madeUp")
        }
    }
}

/// "Any left?": All gone with the amount, Some left, and a soft Back to the made-up amount.
struct WatchAnyLeftScreen: View {
    enum Answer { case allGone, someLeft, back }

    let madeUp: Int
    let answer: (Answer) -> Void
    @Environment(\.watchLook) private var look

    var body: some View {
        let palette = WatchPalette.of(look)
        VStack(alignment: .leading, spacing: WatchPageMargins.current.small ? 5 : 8) {
            Text("Any left?").watchText(.label).foregroundStyle(palette.textMuted)
                .padding(.trailing, WatchPageMargins.current.clockRoom)
            Text("\(madeUp) ml made up").watchText(.line).foregroundStyle(palette.text)
            Spacer(minLength: 0)
            WatchBigButton(title: "All gone", bottle: true, doubleTap: true) { answer(.allGone) }
                .accessibilityLabel("All gone: \(madeUp) millilitres taken")
            HStack(spacing: 6) {
                WatchBigButton(title: "Back", prominent: false, compact: true) { answer(.back) }
                    .frame(maxWidth: 76)
                    .accessibilityLabel("Back to the amount made up")
                WatchBigButton(title: "Some left", prominent: false, compact: true) { answer(.someLeft) }
            }
        }
        .padding(.horizontal, WatchPageMargins.current.side)
    }
}

/// A bottle waiting for its made-up amount before it starts: a new feed's (`feedID` nil) or a
/// bottle's added to this parent's running feed (`21-made-up-at-start.md`).
struct WatchStartAmount: Equatable {
    let milk: MilkKind
    let feedID: String?
    /// A new feed's question goes after 10 minutes (`StartAmountQuestion`).
    var openedAt = Date()
}
