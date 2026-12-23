import FeedingCore
import SwiftUI

/// The Time off tab (`docs/planning/26-time-off.md`): what waits for an answer, who has had how much
/// (one bar with a halfway mark, TO2 B), the month of little days (TO1 A), and the chosen day. The
/// soft "Book time off" button is pinned at the bottom, never coral (coral is Start feed).
struct TimeOffView: View {
    let me: MemberID

    private let model = AppModel.shared
    /// Nil until a day is tapped: today, so the tab still opens on today after midnight.
    @State private var picked: PlainDate?
    /// The month shown, when it isn't the picked day's.
    @State private var monthShown: PlainDate?
    @State private var editing: TimeOffEditor.Mode?
    /// Where a tapped notice scrolls to: its card at the top, or its day.
    @State private var jump: TimeOffJump?
    @State private var width: CGFloat = 0
    @AppStorage("timeOff.range") private var rangeName = TimeOffRange.month.rawValue
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// Two columns on the open iPhone Duo, by the Journal's rule.
    private var twoColumns: Bool { horizontalSizeClass == .regular && width >= 594 }
    /// Sideways with one column (the closed Duo turned): the button moves into the side bar.
    private var addInBar: Bool { verticalSizeClass == .compact && !twoColumns }

    var body: some View {
        // Every minute, so booked time turns into time that has happened by itself.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = context.date
            let zone = model.store.data.householdSettings.timeZone
            let today = PlainDate(now, in: zone)
            let entries = model.store.timeOffEntries
            let sides = ShareSides.current()
            let day = picked ?? today
            let scene = TimeOffScene(entries: entries, sides: sides, me: me, now: now, today: today, zone: zone)
            let range = TimeOffRange(rawValue: rangeName) ?? .month
            let add = { editing = .new(day: day) }
            let addTitle = day < today ? TimeOffText.log : TimeOffText.book
            Group {
                if twoColumns {
                    HStack(alignment: .top, spacing: 0) {
                        TimeOffColumn(jump: jump) {
                            TimeOffTitle().id(TimeOffJump.Place.top)
                            TimeOffNotes(scene: scene, edit: edit)
                            TimeOffBalanceTile(scene: scene, range: range, rangeName: $rangeName)
                        }
                        TimeOffColumn(jump: jump) {
                            TimeOffMonthTile(scene: scene, month: month(day), picked: day, pick: pick, show: { monthShown = $0 })
                            TimeOffDayTile(scene: scene, date: day, edit: edit).id(TimeOffJump.Place.day)
                        }
                        .safeAreaInset(edge: .bottom) { TimeOffAddButton(title: addTitle, action: add) }
                    }
                } else {
                    TimeOffColumn(jump: jump) {
                        TimeOffTitle().id(TimeOffJump.Place.top)
                        TimeOffNotes(scene: scene, edit: edit)
                        TimeOffBalanceTile(scene: scene, range: range, rangeName: $rangeName)
                        TimeOffMonthTile(scene: scene, month: month(day), picked: day, pick: pick, show: { monthShown = $0 })
                        TimeOffDayTile(scene: scene, date: day, edit: edit).id(TimeOffJump.Place.day)
                    }
                    .safeAreaInset(edge: .bottom) {
                        if !addInBar { TimeOffAddButton(title: addTitle, action: add) }
                    }
                }
            }
            .toolbar {
                if addInBar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(action: add) { Label(addTitle, systemImage: "plus") }
                            .tint(Theme.text)
                    }
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .foregroundStyle(Theme.text)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(TimeOffText.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
        .undoCenterCard()
        // A notice tapped with the form open waits until the form closes: nothing typed is lost.
        .sheet(item: $editing, onDismiss: openTapped) { mode in
            TimeOffEditor(mode: mode, me: me) { saved in pick(saved) }
        }
        .onChange(of: NotificationTaps.shared.timeOffRequests, initial: true) { openTapped() }
        #if FEEDING_DEV && targetEnvironment(simulator)
        .task { openForScreenshots() }
        #endif
    }

    private func month(_ day: PlainDate) -> PlainDate { monthShown ?? day.monthStart }

    private func pick(_ day: PlainDate) {
        picked = day
        monthShown = nil
    }

    private func edit(_ off: TimeOff) { editing = .edit(id: off.id) }

    /// A tapped notice opens on its entry's day: at its card while there is one, otherwise at the day.
    private func openTapped() {
        guard editing == nil, let id = NotificationTaps.shared.takePendingTimeOff(), let off = model.store.data.timeOff(id) else { return }
        pick(PlainDate(off.start, in: model.store.data.householdSettings.timeZone))
        let hasCard = !off.isRemoved && model.store.data.timeOffStatus(off) != .agreed
        jump = TimeOffJump(place: hasCard ? .top : .day, count: NotificationTaps.shared.timeOffRequests)
    }

    #if FEEDING_DEV && targetEnvironment(simulator)
    /// `-timeOffDay 4` picks the day that many days from today; `-timeOffForm new` (or an entry's
    /// ID) opens the form; `-timeOffNotice sample-9` does what a tap on a notice about it does.
    private func openForScreenshots() {
        let defaults = UserDefaults.standard
        let today = PlainDate(Date(), in: model.store.data.householdSettings.timeZone)
        if defaults.object(forKey: "timeOffDay") != nil { pick(today.adding(days: defaults.integer(forKey: "timeOffDay"))) }
        if let id = defaults.string(forKey: "timeOffNotice") { NotificationTaps.shared.showTimeOff(id) }
        if let form = defaults.string(forKey: "timeOffForm") {
            editing = form == "new" ? .new(day: picked ?? today) : .edit(id: form)
        }
    }
    #endif
}

/// What every part of the tab draws from, read once for the screen.
struct TimeOffScene: Equatable {
    let entries: [TimeOffEntry]
    let sides: ShareSides
    let me: MemberID
    let now: Date
    let today: PlainDate
    let zone: TimeZone

    func name(_ member: MemberID) -> String { sides.name(member) }

    /// The other parent's name, for an entry of `member`'s: who covers.
    func other(than member: MemberID) -> String {
        [sides.left, sides.right].compactMap { $0 }.first { $0 != member }.map(sides.name) ?? "the other parent"
    }

    func dayAndTime(_ off: TimeOff) -> String { TimeOffText.dayAndTime(off, today: today, in: zone) }
}

/// A place on the tab to scroll to, and which tap asked for it.
private struct TimeOffJump: Equatable {
    enum Place: Hashable { case top, day }
    let place: Place
    let count: Int
}

/// One scrolling column with the page's margins.
private struct TimeOffColumn<Content: View>: View {
    let jump: TimeOffJump?
    @ViewBuilder let content: Content

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: 11) { content }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
            }
            .defaultScrollAnchor(Self.startsAtBottom ? .bottom : nil, for: .initialOffset)
            .onChange(of: jump, initial: true) {
                // A place in the other column is not here, and nothing moves.
                if let jump { scroller.scrollTo(jump.place, anchor: jump.place == .top ? .top : .bottom) }
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Feeding Dev's `-timeOffAtBottom YES` opens the tab at its end, for screenshots.
    private static var startsAtBottom: Bool {
        #if FEEDING_DEV
        UserDefaults.standard.bool(forKey: "timeOffAtBottom")
        #else
        false
        #endif
    }
}

private struct TimeOffTitle: View {
    var body: some View {
        Text(TimeOffText.title)
            .feedText(.title)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Soft and pinned, as the Journal's "Add a first".
private struct TimeOffAddButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: "plus")
                .feedText(.button)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(Theme.background)
    }
}

// MARK: - What waits

/// The cards at the top: an ask to answer, a "Not then" to this parent's ask, and time that passed
/// with no answer.
private struct TimeOffNotes: View {
    let scene: TimeOffScene
    let edit: (TimeOff) -> Void

    var body: some View {
        ForEach(HouseholdData.timeOffToAnswer(scene.entries, me: scene.me, now: scene.now)) { entry in
            TimeOffAskCard(scene: scene, off: entry.timeOff)
        }
        ForEach(HouseholdData.timeOffTurnedDown(scene.entries, me: scene.me, now: scene.now)) { entry in
            TimeOffCard(title: TimeOffText.saidNotThen(scene.other(than: entry.member)), off: entry.timeOff, scene: scene) {
                PillButton("Change it", large: true) { edit(entry.timeOff) }
                PillButton("Remove", large: true) { TimeOffActions.remove(entry.timeOff, me: scene.me) }
            }
        }
        ForEach(scene.entries.filter { $0.passedUnanswered(at: scene.now) }) { entry in
            TimeOffCard(title: TimeOffText.didItHappen, off: entry.timeOff, scene: scene, namesParent: true) {
                PillButton(TimeOffText.itHappened, large: true) { TimeOffActions.confirm(entry.timeOff, me: scene.me) }
                PillButton(TimeOffText.itDidnt, large: true) { TimeOffActions.remove(entry.timeOff, me: scene.me) }
            }
        }
    }
}

private struct TimeOffAskCard: View {
    let scene: TimeOffScene
    let off: TimeOff

    var body: some View {
        let clash = timeOffClashes(off.draft, with: scene.entries, except: off.id).other
        TimeOffCard(title: TimeOffText.asks(scene.name(off.member)), off: off, scene: scene,
                    note: clash.map { TimeOffText.youToo($0.timeOff, in: scene.zone) }) {
            PillButton(TimeOffText.notThen, large: true) { TimeOffActions.answer(off, yes: false, me: scene.me) }
            PillButton(TimeOffText.yes, large: true) { TimeOffActions.answer(off, yes: true, me: scene.me) }
        }
    }
}

/// One card: a title, the day and time, and two big answers.
private struct TimeOffCard<Answers: View>: View {
    let title: String
    let off: TimeOff
    let scene: TimeOffScene
    /// "Sam · …", where the title doesn't say who.
    var namesParent = false
    var note: String?
    @ViewBuilder let answers: Answers
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Each answer has half the width, so at the largest sizes they stack.
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        Tile {
            HStack(alignment: .top, spacing: 10) {
                Avatar(name: scene.name(off.member), colour: scene.sides.colour(off.member))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).feedText(.tileValue)
                    Text((namesParent ? "\(scene.name(off.member)): " : "") + scene.dayAndTime(off)).feedText(.body)
                    if let what = off.what {
                        Text(what).feedText(.subheadline).foregroundStyle(Theme.textMuted)
                    }
                    if let note {
                        Text(note).feedText(.subheadline).foregroundStyle(Theme.textMuted)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            layout { answers }
                .padding(.top, 2)
        }
    }
}

// MARK: - Who has had what (TO2 B)

private struct TimeOffBalanceTile: View {
    let scene: TimeOffScene
    let range: TimeOffRange
    @Binding var rangeName: String

    var body: some View {
        let balance = timeOffBalance(scene.entries, range: range, now: scene.now, timeZone: scene.zone)
        let parents = [scene.sides.left, scene.sides.right].compactMap { $0 }
        Tile(label: "Time off so far") {
            Picker("Time shown", selection: $rangeName) {
                ForEach(TimeOffRange.allCases, id: \.rawValue) { Text(TimeOffText.rangeTitle($0)).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .padding(.bottom, 4)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(parents, id: \.self) { parent in
                        TimeOffTotal(name: scene.name(parent), colour: scene.sides.colour(parent),
                                     taken: balance.taken[parent] ?? 0, booked: balance.booked[parent] ?? 0,
                                     trailing: parent == scene.sides.right)
                    }
                }
                if let left = scene.sides.left, let right = scene.sides.right {
                    let share = balance.share(of: left, against: right)
                    TimeOffBar(share: share, left: scene.sides.mark(left), right: scene.sides.mark(right))
                    Text(share == nil ? TimeOffText.nothingYet : TimeOffText.difference(balance.difference(left, right)))
                        .feedText(.subheadline)
                        .foregroundStyle(share == nil ? Theme.textMuted : Theme.text)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(TimeOffText.spokenBalance(range, parents.map {
                (scene.name($0), balance.taken[$0] ?? 0, balance.booked[$0] ?? 0)
            }))
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// One parent's side: name, what has happened, and what is still booked.
private struct TimeOffTotal: View {
    let name: String
    let colour: ParentColour
    let taken: TimeInterval
    let booked: TimeInterval
    let trailing: Bool

    var body: some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 2) {
            // The picture at the outer edge on both sides, as the bar's two ends.
            HStack(spacing: 7) {
                if !trailing { Avatar(name: name, colour: colour, size: 26) }
                Text(name).feedText(.smallButton)
                if trailing { Avatar(name: name, colour: colour, size: 26) }
            }
            Text(TimeOffText.amount(taken)).feedText(.total)
            Text(booked > 0 ? TimeOffText.booked(booked) : " ")
                .feedText(.small)
                .foregroundStyle(Theme.textMuted)
        }
        .frame(maxWidth: .infinity, alignment: trailing ? .trailing : .leading)
    }
}

/// Both parents share the bar; if they are even, the colours meet at the mark.
private struct TimeOffBar: View {
    /// The left parent's share; nil when nobody has had any.
    let share: Double?
    let left: Color
    let right: Color

    private static let height: CGFloat = 34

    var body: some View {
        // The mark stands 8 points above the bar, with its word clear of it.
        VStack(spacing: 10) {
            Text("Half")
                .feedText(.small)
                .foregroundStyle(Theme.textMuted)
            ZStack {
                if let share {
                    GeometryReader { proxy in
                        // A 2 point gap where they meet; none when one parent has it all.
                        let gap: CGFloat = share > 0 && share < 1 ? 2 : 0
                        let edge = (proxy.size.width - gap) * share
                        HStack(spacing: gap) {
                            left.frame(width: edge)
                            right
                        }
                    }
                } else {
                    Theme.track
                }
            }
            .frame(height: Self.height)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                Capsule()
                    .fill(Theme.text)
                    .frame(width: 5, height: Self.height + 12)
                    .background(Capsule().fill(Theme.surface).padding(-2))
            }
        }
        .padding(.top, 2)
        .padding(.bottom, 12)
        .accessibilityHidden(true)
    }
}

// MARK: - The month (TO1 A)

private struct TimeOffMonthTile: View {
    let scene: TimeOffScene
    let month: PlainDate
    let picked: PlainDate
    let pick: (PlainDate) -> Void
    let show: (PlainDate) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Tile {
            HStack(spacing: 4) {
                arrow("chevron.left", "Month before", to: -1)
                Spacer(minLength: 0)
                Text(TimeOffText.month(month, today: scene.today, in: scene.zone))
                    .feedText(.dayHeading)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                arrow("chevron.right", "Next month", to: 1)
            }
            if dynamicTypeSize.isAccessibilitySize {
                // The little boxes can't hold big letters: a list of the month instead.
                TimeOffMonthList(scene: scene, month: month, picked: picked, pick: pick)
            } else {
                TimeOffMonthGrid(scene: scene, month: month, picked: picked, pick: pick)
            }
            if month != scene.today.monthStart {
                PillButton("Back to today") { pick(scene.today) }
                    .frame(maxWidth: .infinity)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func arrow(_ symbol: String, _ label: String, to months: Int) -> some View {
        Button { show(month.addingMonths(months)) } label: {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}

private struct TimeOffMonthGrid: View {
    let scene: TimeOffScene
    let month: PlainDate
    let picked: PlainDate
    let pick: (PlainDate) -> Void

    private static let boxHeight: CGFloat = 48
    /// A block is never lower than its letter: 15 of the box's 48 points.
    private static let least = 15.0 / 48

    /// A place on the grid: the day there, or an empty place before the 1st.
    private struct Place: Identifiable {
        let id: Int
        let date: PlainDate?
    }

    var body: some View {
        let places = timeOffMonth(month).enumerated().map { Place(id: $0.offset, date: $0.element) }
        VStack(spacing: 6) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 7), spacing: 4) {
                ForEach(0..<7, id: \.self) { index in
                    Text(weekday(index))
                        .feedText(.label)
                        .foregroundStyle(Theme.textMuted)
                        .accessibilityHidden(true)
                }
                ForEach(places) { place in
                    if let date = place.date {
                        cell(date)
                    } else {
                        Color.clear.accessibilityHidden(true)
                    }
                }
            }
            TimeOffKey(sides: scene.sides)
        }
        // The boxes keep their size, so their letters grow only a little (a list takes over at the
        // largest sizes).
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    /// The week from Monday, one letter each.
    private func weekday(_ index: Int) -> String {
        let monday = month.adding(days: 1 - month.weekday)
        return GraphText.midday(monday.adding(days: index), in: scene.zone)
            .formatted(Date.FormatStyle(timeZone: scene.zone).weekday(.narrow))
    }

    private func cell(_ date: PlainDate) -> some View {
        let day = timeOffDay(date, scene.entries, now: scene.now, timeZone: scene.zone, minimum: Self.least)
        let chosen = date == picked
        return Button { pick(date) } label: {
            VStack(spacing: 2) {
                Text("\(date.day)").feedText(.chip)
                TimeOffBox(day: day, sides: scene.sides, height: Self.boxHeight)
                    .background(chosen ? Theme.surface : Theme.track, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .padding(2)
            .frame(maxWidth: .infinity)
            .background(chosen ? Theme.background : .clear, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay {
                if date == scene.today {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.text, lineWidth: 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(TimeOffText.spokenDay(day, today: scene.today, name: scene.name, other: scene.other(than:),
                                                  now: scene.now, in: scene.zone))
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// A day's little picture: the morning at the top, the evening at the bottom.
private struct TimeOffBox: View {
    let day: TimeOffDay
    let sides: ShareSides
    let height: CGFloat

    var body: some View {
        GeometryReader { proxy in
            ForEach(day.blocks) { block in
                let half = day.sideBySide
                let width = half ? (proxy.size.width - 1) / 2 : proxy.size.width
                TimeOffBlockView(block: block, colour: sides.colour(block.member), initial: initial(block.member))
                    .frame(width: width, height: height * (block.bottom - block.top))
                    .offset(x: half && block.member == sides.right ? width + 1 : 0, y: height * block.top)
            }
        }
        .frame(height: height)
    }

    private func initial(_ member: MemberID) -> String {
        sides.name(member).trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "?"
    }
}

/// Solid once it has started, an outline while booked, a broken outline while waiting.
private struct TimeOffBlockView: View {
    let block: TimeOffBlock
    let colour: ParentColour
    let initial: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        Text(initial)
            .feedText(.label)
            .tracking(0)
            .foregroundStyle(block.style == .taken ? Theme.onParentMark : Theme.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(block.style == .taken ? colour.mark : block.style == .booked ? colour.tint : .clear, in: shape)
            .overlay {
                switch block.style {
                case .taken: EmptyView()
                case .booked: shape.strokeBorder(colour.mark, lineWidth: 2)
                case .waiting: shape.strokeBorder(colour.mark, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2.5]))
                }
            }
    }
}

/// Who is which colour, and what an outline means.
private struct TimeOffKey: View {
    let sides: ShareSides

    var body: some View {
        FlowLayout(spacing: 12) {
            ForEach([sides.left, sides.right].compactMap { $0 }, id: \.self) { member in
                item(sides.name(member)) { Circle().fill(sides.mark(member)) }
            }
            item("Booked") { Circle().strokeBorder(Theme.textMuted, lineWidth: 2) }
            item("Waiting") { Circle().strokeBorder(Theme.textMuted, style: StrokeStyle(lineWidth: 1.5, dash: [2.5, 2])) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 2)
        .accessibilityHidden(true)
    }

    private func item(_ title: String, @ViewBuilder dot: () -> some View) -> some View {
        HStack(spacing: 5) {
            dot().frame(width: 11, height: 11)
            Text(title).feedText(.small).foregroundStyle(Theme.textMuted)
        }
    }
}

/// The month in words, for the largest text sizes.
private struct TimeOffMonthList: View {
    let scene: TimeOffScene
    let month: PlainDate
    let picked: PlainDate
    let pick: (PlainDate) -> Void

    var body: some View {
        let days = timeOffMonth(month).compactMap { $0 }
            .map { timeOffDay($0, scene.entries, now: scene.now, timeZone: scene.zone, minimum: 0) }
            .filter { !$0.entries.isEmpty }
        if days.isEmpty {
            Text("No time off this month.").feedText(.body).foregroundStyle(Theme.textMuted)
        }
        ForEach(days, id: \.date) { day in
            Button { pick(day.date) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(TimeOffText.day(day.date, today: scene.today, in: scene.zone)).feedText(.smallButton)
                    ForEach(day.entries) { entry in
                        Text(["\(scene.name(entry.member)): \(TimeOffText.when(entry.timeOff, in: scene.zone))",
                              TimeOffText.status(entry, other: scene.other(than: entry.member), now: scene.now)]
                            .compactMap { $0 }.joined(separator: " · "))
                            .feedText(.body)
                            .foregroundStyle(Theme.textMuted)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(day.date == picked ? .isSelected : [])
        }
    }
}

// MARK: - The chosen day

private struct TimeOffDayTile: View {
    let scene: TimeOffScene
    let date: PlainDate
    let edit: (TimeOff) -> Void

    var body: some View {
        let day = timeOffDay(date, scene.entries, now: scene.now, timeZone: scene.zone, minimum: 0)
        Tile(label: TimeOffText.day(date, today: scene.today, in: scene.zone)) {
            if day.entries.isEmpty {
                Text(TimeOffText.nothingThatDay)
                    .feedText(.body)
                    .foregroundStyle(Theme.textMuted)
            }
            ForEach(day.entries) { entry in
                Button { edit(entry.timeOff) } label: { TimeOffRow(scene: scene, entry: entry) }
                    .buttonStyle(.plain)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// "Sam · Full day · Climbing · Booked      14h ›": a tap opens the form.
private struct TimeOffRow: View {
    let scene: TimeOffScene
    let entry: TimeOffEntry

    var body: some View {
        let off = entry.timeOff
        HStack(spacing: 10) {
            Avatar(name: scene.name(off.member), colour: scene.sides.colour(off.member), size: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(scene.name(off.member)).feedText(.smallButton)
                Text(TimeOffText.line(off, in: scene.zone)).feedText(.subheadline)
                if let status = TimeOffText.status(entry, other: scene.other(than: off.member), now: scene.now) {
                    Text(status).feedText(.subheadline).foregroundStyle(Theme.textMuted)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Text(TimeOffText.amount(off.end.timeIntervalSince(off.start)))
                .feedText(.smallButton)
                .foregroundStyle(Theme.textMuted)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.textMuted)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Change or remove it")
    }
}

// MARK: - What the buttons do

/// Each change with its Undo card.
@MainActor
enum TimeOffActions {
    private static var store: HouseholdStore { AppModel.shared.store }

    static func answer(_ off: TimeOff, yes: Bool, me: MemberID) {
        // The ask changed on the other phone since it was drawn: the new one shows instead.
        guard store.change({ $0.answerTimeOff(off, yes: yes, by: me, now: Date()) }) else { return }
        UndoCenter.shared.show(UndoAction(message: TimeOffText.answered(yes: yes)) {
            store.change { $0.takeBackTimeOffAnswer(to: off, by: me, now: Date()) }
        })
    }

    static func remove(_ off: TimeOff, me: MemberID) {
        change(off, { $0.removeTimeOff(off.id, by: me, now: Date()) }, TimeOffText.removed) { data, _ in
            data.putBackTimeOff(off.id, now: Date())
        }
    }

    static func confirm(_ off: TimeOff, me: MemberID) {
        change(off, { $0.confirmTimeOff(off.id, by: me, now: Date()) }, TimeOffText.logged) { data, before in
            data.takeBackTimeOffConfirm(before, now: Date())
        }
    }

    private static func change(_ off: TimeOff, _ change: (inout HouseholdData) -> Void, _ message: String,
                               undo: @escaping (inout HouseholdData, TimeOff) -> Void) {
        guard let before = store.data.timeOff(off.id) else { return }
        store.change(change)
        guard store.data.timeOff(off.id) != before else { return }
        UndoCenter.shared.show(UndoAction(message: message) {
            store.change { undo(&$0, before) }
        })
    }
}
