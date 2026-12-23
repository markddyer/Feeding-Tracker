import FeedingCore
import SwiftUI

/// Books time off, logs it afterwards, or changes an entry (`docs/planning/26-time-off.md`): who is
/// off, the day, a full day, a half day or certain hours, and what for. One form for time to come
/// and time gone by: the day decides, and the form says what Save will do.
struct TimeOffEditor: View {
    enum Mode: Hashable, Identifiable {
        case new(day: PlainDate)
        case edit(id: String)

        var id: Self { self }
    }

    let me: MemberID
    /// The day saved, so the calendar shows it.
    let onSaved: (PlainDate) -> Void

    private let model = AppModel.shared
    private let zone: TimeZone
    /// The entry being changed, as it was when the form opened.
    private let original: TimeOff?
    /// What the form opened with: a time nobody changed keeps its exact moments.
    private let opened: Fields
    @State private var fields: Fields
    @Environment(\.dismiss) private var dismiss

    /// The form's own values, on the household's clock.
    struct Fields: Equatable {
        var member: MemberID
        var day: PlainDate
        var part: TimeOffPart
        var from: TimeOfDay
        var to: TimeOfDay
        var what = ""

        /// Hours that end at or before their start run into the next day.
        var endsNextDay: Bool { part.times == nil && to < from }

        func span(in zone: TimeZone) -> (start: Date, end: Date) {
            part.span(on: day, in: zone)
                ?? (day.moment(at: from, in: zone), (endsNextDay ? day.adding(days: 1) : day).moment(at: to, in: zone))
        }

        /// The hours the form first offers: the two hours just gone when logging today (time off
        /// nobody planned), otherwise an evening.
        static func hours(on day: PlainDate, now: Date, in zone: TimeZone) -> (from: TimeOfDay, to: TimeOfDay) {
            let quarter = TimeOfDay(now, in: zone).minutesSinceMidnight / 15 * 15
            if day == PlainDate(now, in: zone), quarter >= 9 * 60,
               let from = TimeOfDay(hour: quarter / 60 - 2, minute: quarter % 60), let to = TimeOfDay(hour: quarter / 60, minute: quarter % 60) {
                return (from, to)
            }
            return (TimeOfDay(hour: 19)!, TimeOfDay(hour: 22)!)
        }
    }

    init(mode: Mode, me: MemberID, onSaved: @escaping (PlainDate) -> Void) {
        self.me = me
        self.onSaved = onSaved
        let data = AppModel.shared.store.data
        let zone = data.householdSettings.timeZone
        self.zone = zone
        let now = Date()
        var day = PlainDate(now, in: zone)
        var off: TimeOff?
        switch mode {
        case .new(let picked): day = picked
        case .edit(let id): off = data.timeOff(id)
        }
        original = off
        let start: Fields
        if let off {
            start = Fields(member: off.member, day: PlainDate(off.start, in: zone), part: off.part.times == nil ? .hours : off.part,
                           from: TimeOfDay(off.start, in: zone), to: TimeOfDay(off.end, in: zone), what: off.what ?? "")
        } else {
            let hours = Fields.hours(on: day, now: now, in: zone)
            start = Fields(member: me, day: day, part: .fullDay, from: hours.from, to: hours.to)
        }
        opened = start
        _fields = State(initialValue: start)
    }

    private var draft: TimeOffDraft {
        var same = fields
        same.what = opened.what
        if let original, same == opened {
            // Only the words changed: the moments stay exactly as they were.
            return TimeOffDraft(member: original.member, part: original.part, start: original.start, end: original.end, what: fields.what)
        }
        let span = fields.span(in: zone)
        return TimeOffDraft(member: fields.member, part: fields.part, start: span.start, end: span.end, what: fields.what)
    }

    /// The entry as it is now: it can change on the other phone while the form is open.
    private var current: TimeOff? { original.flatMap { model.store.data.timeOff($0.id) } }

    /// Save would change the day, the time or who is off, so it may ask.
    private func isNewTime(_ draft: TimeOffDraft) -> Bool {
        guard let current else { return true }
        return current.member != draft.member || current.start != draft.start || current.end != draft.end
    }

    /// Why Save can't be tapped.
    private func problem(_ draft: TimeOffDraft) -> String? {
        if current?.isRemoved == true { return TimeOffText.removedElsewhere }
        if fields.part.times == nil, fields.from == fields.to { return TimeOffText.sameTimes }
        // The hour the clocks skip in spring can put the start after the end.
        return draft.end > draft.start ? nil : TimeOffText.clocksChange
    }

    var body: some View {
        let now = Date()
        // What Save leaves: only what this parent changed, over the entry as it is now.
        let typed = draft
        let draft = original.flatMap { from in current.map { model.store.data.timeOffMerging(typed, opened: from.draft, into: $0) } } ?? typed
        let asks = isNewTime(draft) && model.store.data.timeOffAsks(draft, by: me, now: now)
        let sides = ShareSides.current()
        let problem = problem(draft)
        NavigationStack {
            Form {
                if sides.right != nil {
                    Section {
                        WhoDidItPicker(sides: sides, shown: WhoDidIt.Answer(member: fields.member, saved: true)) { fields.member = $0 }
                    } header: {
                        TimeOffFormHeader("Who is off")
                    }
                    .listRowBackground(Theme.surface)
                }
                TimeOffWhenSection(fields: $fields, zone: zone, problem: problem)
                Section {
                    TextField("Optional", text: $fields.what)
                        .onChange(of: fields.what) { _, words in
                            if words.count > TimeOffDraft.wordsLimit { fields.what = String(words.prefix(TimeOffDraft.wordsLimit)) }
                        }
                } header: {
                    TimeOffFormHeader("What for?")
                }
                .listRowBackground(Theme.surface)
                TimeOffOutcomeSection(lines: lines(draft, asks: asks, sides: sides, now: now))
                if let original {
                    Section {
                        Button("Remove", role: .destructive) {
                            TimeOffActions.remove(original, me: me)
                            dismiss()
                        }
                    }
                    .listRowBackground(Theme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .foregroundStyle(Theme.text)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(TimeOffText.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(TimeOffText.title).feedText(.dayHeading).accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.tint(Theme.text) }
                ToolbarItem(placement: .confirmationAction) {
                    // "Ask", so a parent never thinks it is booked when it isn't yet.
                    Button(asks ? "Ask" : "Save") { save() }
                        .disabled(problem != nil)
                        .tint(Theme.text)
                }
            }
        }
    }

    /// What Save will do, and what is already there.
    private func lines(_ draft: TimeOffDraft, asks: Bool, sides: ShareSides, now: Date) -> [String] {
        let other = [sides.left, sides.right].compactMap { $0 }.first { $0 != me }.map(sides.name) ?? "The other parent"
        var lines: [String] = []
        if isNewTime(draft) {
            lines.append(TimeOffText.outcome(asks: asks, past: draft.end <= now, mine: draft.member == me, other: other))
        } else if let current, current.end > now {
            let cover = [sides.left, sides.right].compactMap { $0 }.first { $0 != current.member }.map(sides.name) ?? "the other parent"
            switch model.store.data.timeOffStatus(current) {
            case .waiting: lines.append("Waiting for \(cover).")
            case .declined: lines.append(TimeOffText.askAgain(cover))
            case .agreed: break
            }
        }
        let clashes = timeOffClashes(draft, with: model.store.timeOffEntries, except: original?.id)
        if let same = clashes.same { lines.append(TimeOffText.alreadyOff(sides.name(same.member), same.timeOff, in: zone)) }
        if let both = clashes.other { lines.append(TimeOffText.bothOff(sides.name(both.member), both.timeOff, in: zone)) }
        lines.append(TimeOffText.alarms)
        return lines
    }

    private func save() {
        let now = Date()
        let draft = draft
        let other = ShareSides.current()
        let otherName = [other.left, other.right].compactMap { $0 }.first { $0 != me }.map(other.name) ?? "the other parent"
        if let original {
            // Removed on the other phone just now: the form stays, and says so.
            guard let saved = model.store.change({ $0.changeTimeOff(original.id, to: draft, opened: original.draft, by: me, now: now) })
            else { return }
            onSaved(PlainDate(saved.start, in: zone))
        } else if let off = model.store.change({ $0.addTimeOff(draft, by: me, now: now) }) {
            UndoCenter.shared.show(UndoAction(message: TimeOffText.saved(off, other: otherName, now: now)) {
                AppModel.shared.store.change { $0.removeTimeOff(off.id, by: me, now: Date()) }
            })
            onSaved(PlainDate(off.start, in: zone))
        } else {
            return
        }
        dismiss()
    }
}

private struct TimeOffFormHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title).feedText(.label).foregroundStyle(Theme.textMuted)
    }
}

/// The day, and which part of it.
private struct TimeOffWhenSection: View {
    @Binding var fields: TimeOffEditor.Fields
    let zone: TimeZone
    let problem: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Section {
            DatePicker("Day", selection: Binding {
                GraphText.midday(fields.day, in: zone)
            } set: {
                fields.day = PlainDate($0, in: zone)
            }, displayedComponents: .date)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2),
                      spacing: 8) {
                ForEach(TimeOffPart.known, id: \.self) { part in
                    TimeOffPartButton(part: part, chosen: fields.part == part) { fields.part = part }
                }
            }
            .padding(.vertical, 4)
            if fields.part.times == nil {
                DatePicker("From", selection: time(\.from), displayedComponents: .hourAndMinute)
                DatePicker("To", selection: time(\.to), displayedComponents: .hourAndMinute)
                if problem == nil {
                    let span = fields.span(in: zone)
                    LabeledContent("Time off", value: TimeOffText.length(span.end.timeIntervalSince(span.start), endsNextDay: fields.endsNextDay))
                }
            }
        } header: {
            TimeOffFormHeader("When")
        } footer: {
            if let problem { Text(problem).feedText(.subheadline).foregroundStyle(Theme.notice) }
        }
        .listRowBackground(Theme.surface)
        // The household's clock and days, also when this phone is in another time zone.
        .environment(\.timeZone, zone)
        .environment(\.calendar, calendar)
    }

    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.timeZone = zone
        return calendar
    }

    private func time(_ key: WritableKeyPath<TimeOffEditor.Fields, TimeOfDay>) -> Binding<Date> {
        Binding {
            fields.day.moment(at: fields[keyPath: key], in: zone)
        } set: {
            fields[keyPath: key] = TimeOfDay($0, in: zone)
        }
    }
}

/// "Full day / 07:00 to 21:00".
private struct TimeOffPartButton: View {
    let part: TimeOffPart
    let chosen: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            VStack(alignment: .leading, spacing: 1) {
                Text(TimeOffText.part(part)).feedText(.smallButton)
                Text(TimeOffText.partTimes(part)).feedText(.small)
            }
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(chosen ? Theme.background : Theme.text)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(chosen ? Theme.text : Theme.background, in: RoundedRectangle(cornerRadius: Radius.smallButton))
            .contentShape(RoundedRectangle(cornerRadius: Radius.smallButton))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// What Save will do, in plain words.
private struct TimeOffOutcomeSection: View {
    let lines: [String]

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(lines, id: \.self) { line in
                    Text(line)
                        .feedText(.subheadline)
                        .foregroundStyle(Theme.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6))
    }
}
