import Foundation

/// A breast. Used for feeds and for pumping.
public enum BreastSide: String, Hashable, Sendable, Codable, CaseIterable {
    case left
    case right

    public var other: BreastSide { self == .left ? .right : .left }
}

/// One stretch of breastfeeding on one side. Switching sides adds a segment.
public struct BreastSegment: Hashable, Sendable, Codable, Identifiable {
    public var id: String
    public var side: BreastSide
    /// When this side started. Set while a feed is timed live; nil when logged afterwards.
    public var startedAt: Date?
    /// How long this side lasted, in seconds. Nil when not known.
    public var durationSeconds: Int?

    public init(id: String = UUID().uuidString, side: BreastSide, startedAt: Date? = nil, durationSeconds: Int? = nil) {
        self.id = id
        self.side = side
        self.startedAt = startedAt
        self.durationSeconds = durationSeconds
    }
}

/// What is in a bottle.
public enum MilkKind: String, Hashable, Sendable, Codable, CaseIterable {
    case expressed
    case formula
}

/// One bottle in a feed.
public struct Bottle: Hashable, Sendable, Codable, Identifiable {
    public var id: String
    public var milk: MilkKind
    /// The amount taken. Nil when the amount was skipped; 0 is a real amount (all of it left).
    public var ml: Int?
    /// How much went into the bottle (`docs/planning/18-feeds-per-kilo.md`, FP5). Nil for a bottle
    /// logged without it: older entries, and a bottle whose amounts weren't asked yet. A payload
    /// holding one needs `EventPayload` version 5.
    public var madeUpML: Int?

    public init(id: String = UUID().uuidString, milk: MilkKind, ml: Int? = nil, madeUpML: Int? = nil) {
        self.id = id
        self.milk = milk
        self.ml = ml
        self.madeUpML = madeUpML
    }

    /// What was left in the bottle, when both amounts are known.
    public var leftML: Int? {
        guard let madeUpML, let ml else { return nil }
        return max(0, madeUpML - ml)
    }

    /// Finished: both amounts known and nothing left. Nil when either is unknown, so such a bottle
    /// counts as neither finished nor not (Codex review of the plan, 4).
    public var finished: Bool? {
        guard let madeUpML, let ml else { return nil }
        return ml >= madeUpML
    }
}

/// The one rule for a bottle's two amounts, on the phone, the watch and Siri alike (Codex review
/// of `18-feeds-per-kilo.md`, 4): what was left is from 0 to what was made up, and the amount taken
/// is the difference, 0 included. Anything outside that is turned down, never clamped.
public enum BottleAmounts {
    /// The most a bottle holds on the amount wheels.
    public static let largest = 300

    /// The amount taken, or nil when the two don't fit together.
    public static func taken(madeUp: Int, left: Int) -> Int? {
        guard (1...largest).contains(madeUp), (0...madeUp).contains(left) else { return nil }
        return madeUp - left
    }

    /// A made-up amount given at the start of a feed (`21-made-up-at-start.md`), or nil when there
    /// is none or it doesn't fit: the bottle then starts with no amount, and Finish asks both.
    public static func madeUp(_ ml: Int?) -> Int? {
        guard let ml, (1...largest).contains(ml) else { return nil }
        return ml
    }
}

/// The details of a feed: any mix of breast segments and bottles.
public struct FeedDetails: Hashable, Sendable, Codable {
    public var breast: [BreastSegment]
    public var bottles: [Bottle]

    public init(breast: [BreastSegment] = [], bottles: [Bottle] = []) {
        self.breast = breast
        self.bottles = bottles
    }

    public func ml(of milk: MilkKind) -> Int {
        bottles.lazy.filter { $0.milk == milk }.compactMap(\.ml).reduce(0, +)
    }

    /// The bottles after an editor's save, bottle by bottle (Codex review of
    /// `18-feeds-per-kilo.md`, 3): a bottle the editor changed, added or deleted takes the editor's
    /// version; a bottle it left alone keeps `current`, the phone's copy now, so a change the other
    /// phone made while the editor was open isn't undone. A bottle the editor deleted while the
    /// other phone changed it is kept (the change is newer than what the editor saw).
    public static func bottlesAfterEdit(original: [Bottle], draft: [Bottle], current: [Bottle]) -> [Bottle] {
        let before = Dictionary(original.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let edited = Dictionary(draft.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [Bottle] = []
        for bottle in current {
            guard let was = before[bottle.id] else {
                result.append(bottle)  // added on the other phone
                continue
            }
            if let mine = edited[bottle.id] {
                result.append(mine != was ? mine : bottle)
            } else if bottle != was {
                result.append(bottle)
            }
        }
        let kept = Set(result.map(\.id))
        result += draft.filter { before[$0.id] == nil && !kept.contains($0.id) }
        return result
    }

    /// True when any bottle holds a made-up amount (`EventPayload` version 5).
    public var hasMadeUpAmounts: Bool { bottles.contains { $0.madeUpML != nil } }

    /// Sets a bottle's made-up amount and what was left, together (FP5): the amount taken becomes
    /// the difference. False, and nothing changes, when there is no such bottle or the amounts
    /// don't fit (`BottleAmounts`).
    @discardableResult
    public mutating func setAmounts(bottleID: String, madeUp: Int, left: Int) -> Bool {
        guard let index = bottles.firstIndex(where: { $0.id == bottleID }),
              let taken = BottleAmounts.taken(madeUp: madeUp, left: left) else { return false }
        bottles[index].madeUpML = madeUp
        bottles[index].ml = taken
        return true
    }
}

/// Which side a pumping session used.
public enum PumpSide: String, Hashable, Sendable, Codable, CaseIterable {
    case left
    case right
    case both
}

/// The details of a pumping (expressing) session.
public struct PumpDetails: Hashable, Sendable, Codable {
    public var side: PumpSide
    public var leftML: Int?
    public var rightML: Int?

    public init(side: PumpSide, leftML: Int? = nil, rightML: Int? = nil) {
        self.side = side
        self.leftML = leftML
        self.rightML = rightML
    }

    public var totalML: Int { (leftML ?? 0) + (rightML ?? 0) }

    /// The details after the form's save, part by part (30 Dec 2026, "Amounts that disappeared" in
    /// `20-live-pumping.md`): the side and each amount the form changed take the form's version, and
    /// one it left alone keeps `current`, the phone's copy now. So amounts that came while the form
    /// was open (Finish on the watch or the other phone) are never undone by it, and with an amount
    /// on each side the pump is on both.
    public static func afterEdit(original: PumpDetails, draft: PumpDetails, current: PumpDetails) -> PumpDetails {
        var result = current
        if draft.leftML != original.leftML { result.leftML = draft.leftML }
        if draft.rightML != original.rightML { result.rightML = draft.rightML }
        if draft.side != original.side { result.side = draft.side }
        result.coverAmounts()
        return result
    }
}

/// What was in a nappy (`docs/planning/06-more-than-feeds.md`, Q2: one tap, wee, poo or both).
/// Both may be true. Both false is a dry nappy: it counts as a change, but as neither.
///
/// A poo's colour and consistency are optional and added after the tap (the nappy is saved at
/// once). They mean something only with `poo`; a wee-only nappy has neither. Each merges as a
/// field of its own, so one phone adding the colour while the other adds the consistency keeps
/// both.
public struct NappyDetails: Hashable, Sendable, Codable {
    public var wee: Bool
    public var poo: Bool
    /// Nil when not given.
    public var colour: PooColour?
    /// Nil when not given.
    public var consistency: PooConsistency?

    public init(wee: Bool, poo: Bool, colour: PooColour? = nil, consistency: PooConsistency? = nil) {
        self.wee = wee
        self.poo = poo
        self.colour = colour
        self.consistency = consistency
    }
}

/// A poo's colour. Open, like `EventKind`: a value from a newer app version is kept as it is,
/// and saved back unchanged.
public struct PooColour: RawRepresentable, Hashable, Sendable, Codable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }

    public static let brown: PooColour = "brown"
    public static let yellow: PooColour = "yellow"
    public static let green: PooColour = "green"
    /// Pale or white (R9 of `12-ai-insights-gauntlet.md`, 22 Nov 2026): the NHS asks parents to
    /// mention pale poo to a health visitor or GP. A fact, like the others; never a verdict.
    public static let pale: PooColour = "pale"
    public static let other: PooColour = "other"
    /// The colours this app version offers, in the order it shows them.
    public static let known: [PooColour] = [.brown, .yellow, .green, .pale, .other]
}

/// A poo's consistency. Open, like `PooColour`.
public struct PooConsistency: RawRepresentable, Hashable, Sendable, Codable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }

    public static let liquid: PooConsistency = "liquid"
    public static let loose: PooConsistency = "loose"
    public static let firm: PooConsistency = "firm"
    /// The consistencies this app version offers, in the order it shows them.
    public static let known: [PooConsistency] = [.liquid, .loose, .firm]
}

/// One growth measurement. Any of the three, in whole grams and millimetres, so the numbers are
/// exact on both phones; the screens show kilograms, pounds and ounces, or centimetres.
public struct GrowthDetails: Hashable, Sendable, Codable {
    public var weightGrams: Int?
    public var lengthMM: Int?
    public var headMM: Int?

    public init(weightGrams: Int? = nil, lengthMM: Int? = nil, headMM: Int? = nil) {
        self.weightGrams = weightGrams
        self.lengthMM = lengthMM
        self.headMM = headMM
    }

    /// No measurement at all. The app saves a growth entry only with at least one.
    public var isEmpty: Bool { weightGrams == nil && lengthMM == nil && headMM == nil }
}

/// A medicine or vitamin given. `name` comes from the household's own short list, such as
/// "Vitamin D". `amount` is the parents' own words ("1 drop", "2.5 ml"), never worked out by the
/// app: facts only, no doses.
public struct MedicineDetails: Hashable, Sendable, Codable {
    public var name: String
    public var amount: String?

    public init(name: String, amount: String? = nil) {
        self.name = name
        self.amount = amount
    }
}
