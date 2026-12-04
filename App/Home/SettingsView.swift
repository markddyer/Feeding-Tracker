import FeedingCore
import FeedingInsights
import SwiftUI

/// Settings: this phone's own choices (how you feed, the look, alerts), your colour, the shared
/// household settings, the night rota, and the disclaimer. Shared changes that could silence the
/// other phone go through the acknowledgement rule in `HouseholdData`.
struct SettingsView: View {
    private let model = AppModel.shared
    @AppStorage(FeedingStyle.storageKey) private var feedingStyle = FeedingStyle.breastAndBottle.rawValue
    @AppStorage(LookSetting.storageKey) private var lookSetting = LookSetting.automatic.rawValue
    @State private var colourTaps = 0
    @State private var settingBirthDate = false
    /// The night hours row whose wheel is open under it (`23-night-hours-and-night-jobs.md`).
    @State private var nightWheel: NightEdge?
    @Environment(\.dynamicTypeSize) private var typeSize
    /// "Tell me about new firsts": this phone's own switch (X1, D8).
    @AppStorage(NewFirstNotifier.wantedKey, store: UserDefaults(suiteName: AppConfig.appGroupID))
    private var newFirstNotices = true
    /// Feeding Dev's "Alarms and notices off" (`08-going-live.md`, G4).
    @AppStorage(AppConfig.alertsOffKey, store: UserDefaults(suiteName: AppConfig.appGroupID))
    private var alertsOff = false
    @State private var confirmingAlertsOff = false

    var body: some View {
        let settings = model.store.data.householdSettings
        List {
            Section {
                Text("Settings")
                    .feedText(.title)
                    .accessibilityAddTraits(.isHeader)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            }

            Section {
                Picker("How you feed", selection: $feedingStyle) {
                    ForEach(FeedingStyle.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                }
                .tint(Theme.textMuted)
                Picker("Look", selection: $lookSetting) {
                    ForEach(LookSetting.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                }
                .tint(Theme.textMuted)
                Toggle("Tell me about new firsts", isOn: $newFirstNotices)
            } header: {
                header("This phone")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("New firsts: a quiet notice, with no sound, when the other parent adds a first. At night it goes to the list without lighting the screen.")
                    Text("Bottle only: Start feed asks expressed milk or formula, and there are no Left and Right buttons. The other phone keeps its own choice.")
                    Text("Look: Automatic uses the night look from \(settings.dayHours.nightStart.description) to \(settings.dayHours.dayStart.description), the night rota's hours. Match iPhone follows the phone's Dark Mode.")
                }
                .foregroundStyle(Theme.textMuted)
            }
            .listRowBackground(Theme.surface)

            colourSection

            Section {
                Picker("In the day", selection: style(\.dayStyle)) {
                    Text("Loud alarm").tag(AlertStyle.loudAlarm)
                    Text("Gentle nudge").tag(AlertStyle.gentleNudge)
                }
                .tint(Theme.textMuted)
                Picker("At night, when on duty", selection: style(\.nightStyle)) {
                    Text("Loud alarm").tag(AlertStyle.loudAlarm)
                    Text("Gentle nudge").tag(AlertStyle.gentleNudge)
                }
                .tint(Theme.textMuted)
                Toggle("Nudge when the window opens", isOn: Binding {
                    model.reconciler.preferences.windowOpensNudge
                } set: {
                    model.reconciler.preferences.windowOpensNudge = $0
                })
            } header: {
                header("Alerts on this phone")
            } footer: {
                Text("If no feed is logged \(Int(settings.window.backupAfterClose / 60)) minutes after the alert, a loud backup alarm rings on both phones, day or night.")
                    .foregroundStyle(Theme.textMuted)
            }
            .listRowBackground(Theme.surface)

            Section {
                Toggle("Alerts", isOn: shared(\.window.alertsEnabled))
                Stepper("Window opens after \(hours(settings.window.opensAfter))",
                        value: shared(\.window.opensAfter), in: 3600...(5 * 3600), step: 15 * 60)
                Stepper("Alert after \(hours(settings.window.closesAfter))",
                        value: shared(\.window.closesAfter), in: (2 * 3600)...(6 * 3600), step: 15 * 60)
                Stepper("Backup alarm \(Int(settings.window.backupAfterClose / 60)) min later",
                        value: shared(\.window.backupAfterClose), in: (10 * 60)...(60 * 60), step: 5 * 60)
            } header: {
                header("Both phones")
            } footer: {
                Text("Times run from the start of the last feed.")
                    .foregroundStyle(Theme.textMuted)
            }
            .listRowBackground(Theme.surface)

            rotaSection

            Section {
                NavigationLink {
                    MedicineListEditor()
                } label: {
                    HStack(spacing: 10) {
                        FeedMarkView(.medicine, size: 18, relativeTo: .body)
                        Text("Medicines")
                        Spacer(minLength: 8)
                        Text(AppModel.shared.store.data.medicines.joined(separator: ", "))
                            .foregroundStyle(Theme.textMuted)
                            .lineLimit(1)
                    }
                }
            } header: {
                header("Both phones")
            } footer: {
                Text("Each medicine or vitamin on this list has a Given button on Home.")
                    .foregroundStyle(Theme.textMuted)
            }
            .listRowBackground(Theme.surface)

            breastfeederSection

            journalSection

            moveSection

            insightsSection

            aboutSection
        }
        .scrollContentBackground(.hidden)
        // On the list itself, once: on the Journal section it was attached to each of its parts,
        // and one closed the screen as another opened it (found with the photo picker, 19 Nov 2026).
        .sheet(isPresented: $settingBirthDate) { BirthDateEditor(babyID: model.baby?.name ?? "") }
        .alert("Turn off Test Log's alarms?", isPresented: $confirmingAlertsOff) {
            Button("Turn off", role: .destructive) {
                alertsOff = true
                model.reconciler.runSoon()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Test Log won't ring or send any notice on this phone, test alarms included. Little Log, the real app, keeps alerting.")
        }
        .foregroundStyle(Theme.text)
        .background(Theme.background.ignoresSafeArea())
        // The big Fredoka title is the first row; "Settings" stays the screen's name.
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
        .sensoryFeedback(.selection, trigger: colourTaps)
    }

    /// The disclaimer, then "Worried? Get help now" (R4) and the NHS passages with Parent A's checks
    /// (AI5), and the NHS's licence line, said once where it is easy to find.
    @ViewBuilder
    private var aboutSection: some View {
        let data = model.store.data
        let today = PlainDate(Date(), in: data.householdSettings.timeZone)
        // The feed guides count too (outside review of `18-feeds-per-kilo.md`, 9).
        let toCheck = NHSPassages.needsChecking(data.passageChecks, today: today).count
            + FeedGuides.needingCheck(data.passageChecks, today: today)
        Section {
            Text("Records feeds; not medical advice. If you're worried, contact your midwife, health visitor or GP, or call NHS 111. In an emergency, call 999.")
                .feedText(.subheadline)
            NavigationLink {
                GetHelpNowView()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "phone.fill")
                        .accessibilityHidden(true)
                    Text("Worried? Get help now")
                }
            }
            NavigationLink {
                PassagesListView()
            } label: {
                HStack {
                    Text("NHS information")
                    Spacer(minLength: 8)
                    Text(toCheck == 0 ? "All checked" : "\(toCheck) to check")
                        .foregroundStyle(Theme.textMuted)
                }
            }
        } header: {
            header("About")
        } footer: {
            LicenceLink()
        }
        .listRowBackground(Theme.surface)
    }

    /// Settings › AI insights (step 2, AI9): each parent's yes, the off switch and "What the AI sees".
    private var insightsSection: some View {
        let status = InsightStatus(data: model.store.data, me: model.me, now: Date())
        return Section {
            NavigationLink {
                InsightSettingsView()
            } label: {
                HStack {
                    Text("AI insights")
                    Spacer(minLength: 8)
                    Text(status.short(names: model.memberNames))
                        .foregroundStyle(Theme.textMuted)
                }
            }
            .accessibilityIdentifier("aiInsightsRow")
        } header: {
            header("Both phones")
        } footer: {
            Text("Nothing is sent to the AI until both of you say yes, each on your own phone.")
                .foregroundStyle(Theme.textMuted)
        }
        .listRowBackground(Theme.surface)
    }

    /// "Who breastfeeds?" (DD11): asked once on the "Who did what" page, changed here.
    @ViewBuilder
    private var breastfeederSection: some View {
        let sides = ShareSides.current()
        if sides.right != nil {
            Section {
                Picker(ShareText.breastfeederQuestion, selection: Binding<Breastfeeder?> {
                    AppModel.shared.store.data.breastfeeder
                } set: { answer in
                    guard let answer else { return }
                    AppModel.shared.store.change { $0.setBreastfeeder(answer, now: Date()) }
                }) {
                    if AppModel.shared.store.data.breastfeeder == nil {
                        Text("Not set").tag(Breastfeeder?.none)
                    }
                    ForEach([sides.left, sides.right].compactMap { $0 }, id: \.self) { member in
                        Text(sides.name(member)).tag(Breastfeeder?.some(.member(member)))
                    }
                    Text(ShareText.nobody).tag(Breastfeeder?.some(.nobody))
                }
            } header: {
                header("Both phones")
            } footer: {
                Text(ShareText.breastfeederExplained)
                    .foregroundStyle(Theme.textMuted)
            }
            .listRowBackground(Theme.surface)
        }
    }

    /// Settings › Journal (design review D41), for both phones: the birth date, the household photo
    /// allowance (how much is used, and a change of limit), and whether photos sharing is working.
    @ViewBuilder
    private var journalSection: some View {
        let data = model.store.data
        let babyID = model.baby?.name ?? ""
        let today = PlainDate(Date(), in: data.householdSettings.timeZone)
        let limit = data.photoAllowance
        let used = model.media.tally?.bytesUsed
        Section {
            Button { settingBirthDate = true } label: {
                HStack {
                    Text("Birth date")
                    Spacer(minLength: 8)
                    Text(data.birthDate(babyID: babyID).map { JournalText.date($0, today: today) } ?? "Not set")
                        .foregroundStyle(Theme.textMuted)
                }
            }
            .foregroundStyle(Theme.text)
            // The growth chart's lines on the weight graph (`18-feeds-per-kilo.md`, FP1 C): girls,
            // boys, or none. Only in a build with the WHO data (FP10).
            if GrowthData.isAvailable {
                Picker("Growth chart", selection: Binding<GrowthChart?> {
                    data.growthChart
                } set: { chart in
                    if let chart { model.store.change { $0.setGrowthChart(chart, now: Date()) } }
                }) {
                    if data.growthChart == nil { Text("Not chosen").tag(GrowthChart?.none) }
                    ForEach(GrowthChart.allCases, id: \.self) { Text(GrowthText.choice($0)).tag(GrowthChart?.some($0)) }
                }
                .tint(Theme.textMuted)
                .accessibilityIdentifier("growthChartSetting")
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Photo allowance")
                    Spacer(minLength: 8)
                    Text(used.map { "\(JournalText.bytes($0)) of \(JournalText.bytes(limit))" } ?? JournalText.bytes(limit))
                        .feedText(.subheadline)
                        .foregroundStyle(Theme.textMuted)
                }
                if let used {
                    ProgressView(value: Double(min(used, limit)), total: Double(max(limit, 1)))
                        .tint(Theme.textMuted)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .combine)
            Picker("Change the allowance", selection: Binding {
                limit
            } set: { bytes in
                model.store.change { $0.setPhotoAllowance(bytes, now: Date()) }
            }) {
                ForEach(Self.allowances(including: limit), id: \.self) { Text(JournalText.bytes($0)).tag($0) }
            }
            .tint(Theme.textMuted)
            HStack {
                Text("Photos sharing")
                Spacer(minLength: 8)
                Text(photosSharing).foregroundStyle(Theme.textMuted)
            }
            .accessibilityElement(children: .combine)
        } header: {
            header("Journal · both phones")
        } footer: {
            Text("Photos and videos of firsts use the iCloud storage of the parent who shares the household. Feeds always come first.")
                .foregroundStyle(Theme.textMuted)
        }
        .listRowBackground(Theme.surface)
    }

    /// The move from Feeding Dev (`08-going-live.md`): in Feeding Dev, its alarms switch and the
    /// move file; in Feeding, bringing the file in.
    @ViewBuilder
    private var moveSection: some View {
        #if FEEDING_DEV
        Section {
            Toggle("Alarms and notices off", isOn: Binding {
                alertsOff
            } set: { off in
                if off {
                    confirmingAlertsOff = true
                } else {
                    alertsOff = false
                    model.reconciler.runSoon()
                }
            })
            NavigationLink("Move to Little Log") { MoveOutScreen() }
        } header: {
            header("Test Log · this phone")
        } footer: {
            Text("For testing beside Little Log, the real app. Turn the alarms and notices off only once Little Log shows your entries and has its alarms set.")
                .foregroundStyle(Theme.textMuted)
        }
        .listRowBackground(Theme.surface)
        #else
        Section {
            NavigationLink("Bring in from Test Log") { MoveInScreen() }
        } header: {
            header("From Test Log")
        } footer: {
            Text("Once, after setting up: brings in what you logged in Test Log, from the move file it makes on this phone.")
                .foregroundStyle(Theme.textMuted)
        }
        .listRowBackground(Theme.surface)
        #endif
    }

    /// 1, 2, 5 or 10 GB, and the household's own if it is another.
    static func allowances(including current: Int64) -> [Int64] {
        let steps: [Int64] = [1, 2, 5, 10].map { $0 * 1_000_000_000 }
        return steps.contains(current) ? steps : (steps + [current]).sorted()
    }

    /// "On", "Waiting", or "Removing access to photos" (outside voice OE7).
    private var photosSharing: String {
        let media = model.media
        if media.removingAccess { return "Removing access to photos" }
        switch media.shareState {
        case .ready: return media.otherParentWaiting ? "Waiting for the other phone" : "On"
        case .waiting: return "Waiting"
        case .settingUp: return "Setting up"
        case .off: return AppConfig.photosEnabled ? "Off" : "Not in this app yet"
        }
    }

    /// Six colours, each showing this parent's initial. The other parent's colour shows their
    /// initial and can't be picked, so the nights row always shows two colours.
    @ViewBuilder
    private var colourSection: some View {
        let me = model.me
        let colours = model.memberColours
        let names = model.memberNames
        let mine = me.flatMap { colours[$0] } ?? .sunflower
        let other = colours.first { $0.key != me }
        Section {
            HStack(spacing: 6) {
                ForEach(ParentColour.allCases, id: \.self) { colour in
                    let taken = other?.value == colour && colour != mine
                    let initialOf = taken ? (other.flatMap { names[$0.key] } ?? "Other parent") : (me.flatMap { names[$0] } ?? "You")
                    Button {
                        guard let me else { return }
                        colourTaps += 1
                        model.store.change { $0.setColour(colour.rawValue, of: me, now: Date()) }
                    } label: {
                        Avatar(name: initialOf, colour: colour, size: 36)
                            .overlay {
                                if colour == mine {
                                    Circle().stroke(Theme.text, lineWidth: 3).padding(-5)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .disabled(taken || me == nil)
                    .accessibilityLabel(taken ? "\(colour.title), the other parent's colour" : colour.title)
                    .accessibilityAddTraits(colour == mine ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
            // Six circles must fit across the phone, so the row stops growing here.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        } header: {
            header("Your colour")
        } footer: {
            Text("\(mine.title). It marks you in the nights row and in History, on both phones.")
                .foregroundStyle(Theme.textMuted)
        }
        .listRowBackground(Theme.surface)
    }

    @ViewBuilder
    private var rotaSection: some View {
        let data = model.store.data
        let members = data.plainRecords(of: .member).map { MemberID(rawValue: $0.name) }
        let names = model.memberNames
        let otherName = model.me.flatMap { me in members.first(where: { $0 != me }) }.flatMap { names[$0] }
        Section {
            nightRow(.starts, choices: DayHours.nightStartChoices, keyPath: \.nightStart)
            nightRow(.ends, choices: DayHours.nightEndChoices, keyPath: \.dayStart)
            if let me = model.me, members.count == 2, let other = members.first(where: { $0 != me }) {
                let tonight = HomeFacts(data: data, babyID: model.baby?.name ?? "", me: me, names: names, now: Date()).tonight
                let onDuty = data.householdState.roster(for: me).onDuty(night: tonight)
                Picker("On tonight", selection: Binding {
                    data.rota == nil ? nil : onDuty
                } set: { (chosen: MemberID?) in
                    guard let chosen else { return }
                    let rota = Rota(startDate: tonight, firstOnDuty: chosen, secondOnDuty: chosen == me ? other : me)
                    model.store.change { $0.setRota(rota, by: me, now: Date()) }
                }) {
                    Text("Not set").tag(MemberID?.none)
                    Text(names[me] ?? "You").tag(MemberID?.some(me))
                    Text(names[other] ?? "The other parent").tag(MemberID?.some(other))
                }
                .tint(Theme.textMuted)
            } else {
                Text("The rota can be set once both parents are in the household.")
                    .foregroundStyle(Theme.textMuted)
            }
        } header: {
            header("Night rota")
        } footer: {
            Text("Both phones use these hours: who is alerted at night, the night look, and what counts as last night. A change waits for \(otherName.map { "\($0)'s phone" } ?? "the other phone") to see it. Until then, this phone alerts as if it were on duty. The parents take turns night by night from the night you choose. Either parent can take a night from the home screen.")
                .foregroundStyle(Theme.textMuted)
        }
        .listRowBackground(Theme.surface)
    }

    /// The two night hours rows.
    enum NightEdge: Hashable {
        case starts, ends

        var title: String { self == .starts ? "Night starts" : "Night ends" }
    }

    /// "Night starts 21:00": a tap opens the wheel under it, every 15 minutes within the limits
    /// (NH2 A); a turn of the wheel is one shared change, under the acknowledgement rule. A time
    /// outside the limits (set by an older build or by hand) stays on the wheel as it is.
    @ViewBuilder
    private func nightRow(_ edge: NightEdge, choices: [TimeOfDay], keyPath: WritableKeyPath<DayHours, TimeOfDay>) -> some View {
        let hours: WritableKeyPath<HouseholdSettings, DayHours> = \.dayHours
        let value = shared(hours.appending(path: keyPath))
        let open = nightWheel == edge
        Button {
            withAnimation(.snappy) { nightWheel = open ? nil : edge }
        } label: {
            let time = Text(value.wrappedValue.description)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(open ? Theme.text : Theme.textMuted)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Theme.track, in: Capsule())
            // At the largest text sizes the time goes under the name, so it never breaks.
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    Text(edge.title).foregroundStyle(Theme.text)
                    time
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            } else {
                HStack {
                    Text(edge.title).foregroundStyle(Theme.text)
                    Spacer()
                    time
                }
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(edge.title), \(value.wrappedValue.description)")
        .accessibilityHint(open ? "Hides the time wheel" : "Shows the time wheel")
        if open {
            let shown = choices.contains(value.wrappedValue) ? choices : (choices + [value.wrappedValue]).sorted()
            Picker(edge.title, selection: value) {
                ForEach(shown, id: \.self) { time in
                    Text(time.description).monospacedDigit().tag(time)
                }
            }
            .pickerStyle(.wheel)
            .frame(maxHeight: 150)
        }
    }

    /// A section's small upper-case label, as on the tiles.
    private func header(_ title: String) -> some View {
        Text(title).feedText(.label).foregroundStyle(Theme.textMuted)
    }

    private func style(_ keyPath: WritableKeyPath<MemberPreferences, AlertStyle>) -> Binding<AlertStyle> {
        Binding {
            model.reconciler.preferences[keyPath: keyPath]
        } set: { value in
            model.reconciler.preferences[keyPath: keyPath] = value
        }
    }

    /// A shared setting. The change is recorded with the acknowledgement rule.
    private func shared<Value: Equatable>(_ keyPath: WritableKeyPath<HouseholdSettings, Value>) -> Binding<Value> {
        Binding {
            model.store.data.householdSettings[keyPath: keyPath]
        } set: { value in
            guard let me = model.me else { return }
            model.store.change { $0.updateHouseholdSettings(by: me, now: Date()) { $0[keyPath: keyPath] = value } }
        }
    }

    private func hours(_ seconds: TimeInterval) -> String {
        AlertText.duration(seconds)
    }
}
