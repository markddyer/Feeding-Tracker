import AppIntents
import FeedingCore
import Foundation

// Shared by the app and the widget extension: the extension needs the types to build the
// control and the widget's buttons, but every action runs in the app's own process
// (`allowedExecutionTargets`, and `LiveActivityIntent`, which Apple documents as running in the
// app's process when tapped in a widget). So a feed started from the Lock Screen saves, sets this
// phone's alarms and goes to the other phone exactly as a tap in the app does. The app is woken in
// the background for it.

/// The bottle a button starts (the user's choice of 16 Nov 2026): chosen when the button is
/// added, so a bottle-only parent can have one button per milk.
enum ControlBottle: String, AppEnum {
    case later
    case formula
    case expressed

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Bottle"
    static let caseDisplayRepresentations: [ControlBottle: DisplayRepresentation] = [
        .later: "Choose later",
        .formula: "Formula",
        .expressed: "Expressed milk",
    ]

    var kind: MilkKind? {
        switch self {
        case .later: nil
        case .formula: .formula
        case .expressed: .expressed
        }
    }

    /// The button's icon. Small Control Center buttons show only the icon, so the two milks
    /// get letters (the user's choice of 16 Nov 2026): a circled F and a circled E.
    var symbol: String {
        switch self {
        case .later: "waterbottle"
        case .formula: "f.circle.fill"
        case .expressed: "e.circle.fill"
        }
    }

    /// The button's name in Control Center.
    var buttonTitle: String {
        switch self {
        case .later: "Feed"
        case .formula: "Formula"
        case .expressed: "Expressed milk"
        }
    }
}

/// "Start feed" from Siri, a shortcut, the Action Button or Spotlight. On a bottle-only phone,
/// with no bottle named, Siri asks "Formula or expressed milk?", as Start feed does in the app;
/// then, for a bottle, how much was made up, read back for a yes, before the feed starts
/// (`docs/planning/21-made-up-at-start.md`, MU1 B and MU3 A). The Lock Screen widget's buttons
/// can't ask: they pass `asksAmount: false`, and Finish asks both amounts.
struct StartFeedIntent: AppIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Start feed"
    static let description = IntentDescription("Starts a feed now, after asking breast, formula or expressed milk.")
    static let supportedModes: IntentModes = .background
    /// Works on a locked phone, with no Face ID (the user's choice of 16 Nov 2026).
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed
    static var allowedExecutionTargets: IntentExecutionTargets { [.main] }

    @Parameter(title: "Bottle", requestValueDialog: "Formula or expressed milk?")
    var milk: MilkChoice?

    /// The bottle's made-up amount; a Shortcut may fill it, and it is read back like any other.
    @Parameter(title: "Made up (ml)")
    var madeUp: Int?

    /// False for the Lock Screen widget's buttons: a button can't ask (neither the amount nor, on a
    /// breast-and-bottle phone, what the feed is).
    @Parameter(title: "Ask the amount", default: true)
    var asksAmount: Bool

    /// What the feed is, on a breast-and-bottle phone (`22-milk-type-at-start.md`, MT2 A).
    @Parameter(title: "Feed")
    var start: FeedStartChoice?

    /// The side, after "Breast".
    @Parameter(title: "Side")
    var side: StartSideChoice?

    init() {}

    init(milk: MilkChoice?, asksAmount: Bool = true) {
        self.milk = milk
        self.asksAmount = asksAmount
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        #if FEEDING_WIDGETS
        let said = try QuickFeedError.refuse()
        #else
        // When "Start a feed" was said: a breastfeed (or a feed with nothing chosen) starts then,
        // not after Siri's questions, which would move the alerts later (Codex review of doc 22, 1).
        let spoken = Date()
        // A saved Shortcut's Feed may name the milk (Codex review of doc 22, 5). A button that
        // can't ask never asks, even one drawn before the phone became bottle-only (4).
        let named = milk?.kind ?? start?.milk
        if named == nil, asksAmount, QuickFeedRunner.isBottleOnly {
            throw $milk.needsValueError("Formula or expressed milk?")
        }
        let running = await QuickFeedRunner.feedRunning
        // What the feed is, on a breast-and-bottle phone ("Breast, formula or expressed milk?"),
        // then for a bottle its amount (MU1 B). Going quiet, Cancel, two noes, or a place that can't
        // ask (a Shortcut with no one to answer, a widget button drawn before the update) still
        // start the feed, with what was answered, as "Start a feed" was said, and Finish asks the
        // rest: nothing said is lost (`15-hands-free-siri.md`; outside review of doc 21, 1). Not
        // asked while a feed runs: the start would be turned down anyway.
        var kind = named
        var startSide: BreastSide?
        if kind == nil, asksAmount, !running {
            let answer = await SiriFeedStart.ask($start, side: $side, given: start, givenSide: side,
                                                 next: QuickFeedRunner.nextSide)
            kind = answer.milk
            startSide = answer.side
        }
        var amount: Int?
        if let kind, asksAmount, !running {
            amount = try? await SiriAmount.askMadeUp($madeUp, milk: kind, given: madeUp)
        }
        // A bottle starts once its amount is in (MU1 B); anything else when it was said.
        let said = await QuickFeedRunner.start(bottle: kind, madeUp: amount, side: startSide, now: kind == nil ? spoken : Date())
        #endif
        return .result(dialog: "\(said)")
    }
}

/// "Finish feed": finishes the feed running now, whoever started it. Said to Siri (or from the
/// Action Button), Siri then asks what the feed is missing, one question at a time: the sides, or a
/// bottle's amount, read back for a "yes" (`docs/planning/15-hands-free-siri.md`, V1 and V2). The
/// Lock Screen widget's button can't ask, so it finishes with no questions.
struct FinishFeedIntent: AppIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Finish feed"
    static let description = IntentDescription("Finishes the feed running now, then asks for the sides or the amount.")
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed
    static var allowedExecutionTargets: IntentExecutionTargets { [.main] }

    /// False for the Lock Screen widget's button.
    @Parameter(title: "Ask for the details", default: true)
    var asksDetails: Bool

    @Parameter(title: "Sides")
    var sides: SidesChoice?

    @Parameter(title: "Bottle")
    var milk: MilkChoice?

    @Parameter(title: "Amount (ml)")
    var ml: Int?

    /// A bottle's made-up amount and what was left (`18-feeds-per-kilo.md`, FP8).
    @Parameter(title: "Made up (ml)")
    var madeUp: Int?

    @Parameter(title: "Left (ml)")
    var left: Int?

    static var parameterSummary: some ParameterSummary {
        Summary("Finish feed")
    }

    init() {}

    init(asksDetails: Bool) {
        self.asksDetails = asksDetails
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        #if FEEDING_WIDGETS
        let said = try QuickFeedError.refuse()
        #else
        let said = asksDetails ? await VoiceRunner.finish(self) : await QuickFeedRunner.finish()
        #endif
        return .result(dialog: "\(said)")
    }
}

/// The buttons' action, in Control Center and on the Lock Screen widget: on starts a feed with
/// the button's bottle, off finishes the feed running. Never asks anything: a button can't.
struct FeedToggleIntent: SetValueIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Start or finish a feed"
    static let isDiscoverable = false
    static let supportedModes: IntentModes = .background
    /// One tap on the Lock Screen or in Control Center, with no Face ID, even when locked (the
    /// user's choice of 16 Nov 2026, knowing that a stray Start moves the next alarm later
    /// until it is discarded).
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed
    static var allowedExecutionTargets: IntentExecutionTargets { [.main] }

    @Parameter(title: "Feed running")
    var value: Bool

    @Parameter(title: "Bottle", default: .later)
    var bottle: ControlBottle

    init() {}

    init(bottle: ControlBottle) {
        self.bottle = bottle
    }

    /// A widget button: starts (`true`) or finishes (`false`).
    init(value: Bool, bottle: ControlBottle) {
        self.value = value
        self.bottle = bottle
    }

    func perform() async throws -> some IntentResult {
        #if FEEDING_WIDGETS
        _ = try QuickFeedError.refuse()
        #else
        if value {
            _ = await QuickFeedRunner.start(bottle: bottle.kind)
        } else {
            _ = await QuickFeedRunner.finish()
        }
        #endif
        return .result()
    }
}

/// The settings of a Control Center button, asked when it is added: which bottle it starts.
struct FeedControlConfiguration: ControlConfigurationIntent {
    static let title: LocalizedStringResource = "Feed button"
    static let description = IntentDescription("Choose the bottle this button starts, or choose it later in the app.")

    @Parameter(title: "Bottle", default: .later)
    var bottle: ControlBottle

    init() {}
}

/// Only if the system ever ran an action in the widget extension instead of the app: it says so,
/// rather than seeming to work while saving nothing.
enum QuickFeedError: Error, CustomLocalizedStringResourceConvertible {
    case openTheApp

    var localizedStringResource: LocalizedStringResource {
        "Open Little Log to start or finish the feed there."
    }

    static func refuse() throws -> String {
        throw QuickFeedError.openTheApp
    }
}
