import FeedingCore
import FeedingInsights
import SwiftUI

/// The app's root: once there is a household, five tabs (Home, History and Graphs, the user's
/// choice of 16 Nov 2026, the Journal, design review D27, and Time off, `26-time-off.md`), with Settings in Home's top bar. Both are system bars, so the iPhone
/// Duo moves them into its side bar by itself.
struct ContentView: View {
    private let model = AppModel.shared
    @AppStorage("setup.disclaimerSeen") private var disclaimerSeen = false
    @AppStorage("setup.inviteOffered") private var inviteOffered = false
    @AppStorage("setup.permissionsAsked") private var permissionsAsked = false
    @AppStorage(FeedingStyle.storageKey) private var feedingStyle = ""
    @AppStorage(LookSetting.storageKey) private var lookSetting = LookSetting.automatic.rawValue
    /// The last tap's Undo, shown under the home screen's buttons, from either column.
    @State private var undo: UndoAction?
    /// The arrangement's width and the home column's width. The second column is showing when the
    /// home column is clearly narrower than the whole (`ArrangementView` gives no direct signal).
    @State private var arrangementWidth: CGFloat = 0
    @State private var homeWidth: CGFloat = 0
    /// The screens opened from Home's top bar, so a tapped notification can go back to Home.
    @State private var path = NavigationPath()
    /// The Journal tab's screens, so a notice of a new first can open that first's page.
    @State private var journalPath = NavigationPath()
    /// A first a tapped notice asked for, handed to the Journal to open (`JournalView.openTarget`).
    @State private var journalTarget: String?
    /// When an unanswered ask last ran out, so its badge goes.
    @State private var badgeAt = Date.distantPast
    @State private var tab: MainTab = Self.firstTab
    @Environment(\.scenePhase) private var scenePhase

    private enum MainTab: String, Hashable { case home, history, graphs, journal, timeOff }
    /// The last tab, kept by iOS if it closes the app in the background, so a day return finds it
    /// (Codex review of D40); not after the parent quits the app.
    @SceneStorage("mainTab") private var savedTab: String?

    private enum Screen: Hashable {
        case settings
        #if FEEDING_DEV
        case tests
        #endif
    }

    /// Home, or in Feeding Dev the tab named by `-startTab history`, `graphs`, `journal` or
    /// `timeOff` (for screenshots).
    private static var firstTab: MainTab {
        #if FEEDING_DEV
        switch UserDefaults.standard.string(forKey: "startTab") {
        case "history": return .history
        case "graphs": return .graphs
        case "journal": return .journal
        case "timeOff": return .timeOff
        default: return .home
        }
        #else
        return .home
        #endif
    }

    private var secondColumnShowing: Bool {
        DayColumn.isShowing(homeWidth: homeWidth, arrangementWidth: arrangementWidth)
    }

    var body: some View {
        #if FEEDING_DEV
        if let screen = UserDefaults.standard.string(forKey: "openScreen"), screen != "ask", let me = model.me,
           let baby = model.baby {
            DevScreen(name: screen, me: me, babyID: baby.name)
                .tint(Theme.accent)
        } else {
            main
        }
        #else
        main
        #endif
    }

    private var main: some View {
        Group {
            #if FEEDING_DEV
            if UserDefaults.standard.bool(forKey: "designGallery") {
                NavigationStack { DesignGalleryView() }
            } else {
                root
            }
            #else
            root
            #endif
        }
        // A tapped notification about an ask goes back to Home, where its card is.
        .onChange(of: NotificationTaps.shared.homeRequests) {
            path = NavigationPath()
            tab = .home
        }
        // A tapped notice of a new first opens its page, at any hour (design review D18, eng2 D1);
        // also when the tap started the app, before these screens were there.
        .onChange(of: NotificationTaps.shared.firstRequests) { openTappedFirst() }
        // A Siri question (AI insights step 4) opens Ask on Home, once no form or panel is open:
        // an open form stays in front (F13). Ask already open takes it as it is.
        .onChange(of: NotificationTaps.shared.askRequests, initial: true) {
            if NotificationTaps.shared.takeAskRequest() { openAskForSiri() }
        }
        #if FEEDING_DEV
        // `-siriQuestion "<words>"`: hands the words in as the Siri action does, a moment after
        // launch (tap tests: Siri can't be driven in the simulator).
        .task(id: journalReady) {
            guard journalReady, let words = UserDefaults.standard.string(forKey: "siriQuestion") else { return }
            try? await Task.sleep(for: .seconds(1.5))
            _ = SiriQuestions.shared.receive(words)
        }
        #endif
        // At night, coming back after more than 5 minutes away opens Home (D40).
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .background { NotificationTaps.shared.leftScreen() }
            if phase == .active {
                cameBack()
                lookAtCards()
            }
        }
        .onChange(of: tab) {
            savedTab = tab.rawValue
            lookAtCards()
        }
        // A sync that brings the other parent's yes or late entries (step 2 O7); never the check
        // every minute that brings nothing, which would ask for a card again each time.
        .onChange(of: model.sync.lastNewsAt) { lookAtCards() }
        .onAppear {
            #if FEEDING_DEV
            guard UserDefaults.standard.string(forKey: "startTab") == nil else { return }
            #endif
            if let savedTab, let restored = MainTab(rawValue: savedTab) { tab = restored }
        }
        .onChange(of: journalReady, initial: true) {
            openTappedFirst()
            // The export's notice that started the app: the Journal opens its Export screen.
            if journalReady, NotificationTaps.shared.pendingExport || NotificationTaps.shared.pendingBook { tab = .journal }
            if journalReady, NotificationTaps.shared.pendingTimeOff != nil { tab = .timeOff }
        }
        // A tapped notice about time off opens its tab, at the entry's day (`TimeOffView`).
        .onChange(of: NotificationTaps.shared.timeOffRequests) { if journalReady { tab = .timeOff } }
        // The export's notice: the Journal tab, which opens the Export screen as it was left.
        .onChange(of: NotificationTaps.shared.exportRequests) { if journalReady { tab = .journal } }
        .onChange(of: feedingStyle, initial: true) {
            model.widgets.feedingStyleChanged(feedingStyle)
            model.watch.update(model)
        }
        // The watch shows the same look as this phone.
        .onChange(of: lookSetting) {
            model.watch.update(model)
        }
        // Coral for controls (switches, pickers); the top bar's buttons use the text colour
        // as in the approved mockup, because coral text on cream is hard to read.
        .tint(Theme.accent)
        #if FEEDING_DEV
        .modifier(AlarmSpikeHooks())
        #endif
    }

    @ViewBuilder
    private var root: some View {
        if SetupView.isComplete(disclaimerSeen: disclaimerSeen, inviteOffered: inviteOffered,
                                permissionsAsked: permissionsAsked, feedingStyle: feedingStyle),
           let me = model.me, let baby = model.baby {
            // The asks about time off this parent has to answer: the tab's badge.
            let asks = HouseholdData.timeOffToAnswer(model.store.timeOffEntries, me: me, now: max(Date(), badgeAt))
            TabView(selection: $tab) {
                Tab("Home", systemImage: "house", value: MainTab.home) {
                    home(me: me, babyID: baby.name)
                        .tint(Theme.accent)
                }
                Tab("History", systemImage: "clock.arrow.circlepath", value: MainTab.history) {
                    NavigationStack { HistoryView() }
                        .tint(Theme.accent)
                }
                Tab("Graphs", systemImage: "chart.bar", value: MainTab.graphs) {
                    NavigationStack { GraphsView() }
                        .tint(Theme.accent)
                }
                Tab("Journal", systemImage: "book.closed", value: MainTab.journal) {
                    // Never coral here: coral is for Start feed only (design review D5).
                    NavigationStack(path: $journalPath) {
                        JournalView(me: me, babyID: baby.name, path: $journalPath, target: $journalTarget)
                    }
                    .tint(Theme.text)
                }
                Tab(TimeOffText.title, systemImage: "calendar", value: MainTab.timeOff) {
                    NavigationStack { TimeOffView(me: me) }
                        .tint(Theme.text)
                }
                .badge(asks.count)
            }
            // An ask nobody answered leaves the badge when its time is over.
            .task(id: asks.map(\.timeOff.end).min()) {
                guard let end = asks.map(\.timeOff.end).min() else { return }
                try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow) + 1))
                if !Task.isCancelled { badgeAt = Date() }
            }
            // The chosen tab in the text colour, as the top bar's buttons: coral on cream is hard
            // to read. Each tab sets coral again for its own controls.
            .tint(Theme.text)
        } else {
            NavigationStack {
                SetupView()
                    .navigationTitle("Little Log")
                    .toolbar(removing: .title)
                    .modifier(TopBar(settings: model.baby != nil))
            }
        }
    }

    /// Back on the screen (design review D40, eng2 D1 and D3, `ReturnRule`): at night after more
    /// than 5 minutes away, Home's main screen, so Start feed is in front; never over a tap just
    /// made, and never with a form or panel open (nothing typed is lost); by day, as it was. A tap
    /// that comes after this still opens its own target.
    /// The AI cards (step 2 S13, O7): only for the tab on screen, with the app in front; Home has
    /// the morning card, Graphs "This week". `InsightCards` decides whether one is made.
    private func lookAtCards() {
        guard scenePhase == .active else { return }
        switch tab {
        case .home: Task { await InsightEngine.shared.look(.morning) }
        case .graphs: Task { await InsightEngine.shared.look(.week) }
        case .history, .journal, .timeOff: break
        }
    }

    private func cameBack() {
        let taps = NotificationTaps.shared
        var away = taps.timeAway()
        taps.clearDeparture()
        Task {
            // A tap can arrive just after the return: it is given a moment, then wins (OV1).
            try? await Task.sleep(for: .milliseconds(800))
            guard journalReady else { return }
            let settings = model.store.data.householdSettings
            var now = Date()
            #if FEEDING_DEV && targetEnvironment(simulator)
            // `-pretendReturn night` (or `day`): as if back at 03:00 (or 14:00) on the household's
            // clock after 10 minutes away (tap tests); only on a real return.
            if let pretend = UserDefaults.standard.string(forKey: "pretendReturn"), away != nil {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = settings.timeZone
                away = 600
                now = calendar.date(bySettingHour: pretend == "night" ? 3 : 14, minute: 0, second: 0, of: Date()) ?? now
            }
            #endif
            let outcome = ReturnRule.outcome(tapped: taps.tappedSinceLeaving, awayFor: away, at: now,
                                             dayHours: settings.dayHours, timeZone: settings.timeZone,
                                             formOpen: Self.somethingOpen() || taps.formsOpen > 0)
            guard outcome == .home else { return }
            path = NavigationPath()
            tab = .home
        }
    }

    /// True while a form, panel or question is open over the tabs.
    private static func somethingOpen() -> Bool {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .contains { $0.isKeyWindow && $0.rootViewController?.presentedViewController != nil }
    }

    /// The tabs are showing (setup is done), so the Journal can open a tapped first.
    private var journalReady: Bool {
        SetupView.isComplete(disclaimerSeen: disclaimerSeen, inviteOffered: inviteOffered,
                             permissionsAsked: permissionsAsked, feedingStyle: feedingStyle)
            && model.me != nil && model.baby != nil
    }

    /// Waits until no form, panel or other sheet is open (Ask itself aside), then goes to Home and
    /// opens Ask. Its answer is kept meanwhile, so nothing is lost while a form stays in front.
    private func openAskForSiri() {
        Task {
            while !QuestionsView.isOpen, Self.somethingOpen() || NotificationTaps.shared.formsOpen > 0 {
                try? await Task.sleep(for: .milliseconds(500))
            }
            guard !QuestionsView.isOpen else { return }
            path = NavigationPath()
            tab = .home
            NotificationTaps.shared.openAsk()
        }
    }

    /// The first a notice was tapped for goes to the Journal tab, which opens it once it can;
    /// until the tabs are showing, it stays waiting (Codex review of X1).
    private func openTappedFirst() {
        guard journalReady, let id = NotificationTaps.shared.takePendingFirst() else { return }
        tab = .journal
        journalTarget = id
    }

    private func home(me: MemberID, babyID: String) -> some View {
        NavigationStack(path: $path) {
            // The unfolded iPhone Duo shows the day's tiles and feeds beside the home screen;
            // anywhere narrower shows the home screen alone (`05-visual-redesign.md`, "The Duo
            // unfolded"). On a real Duo the column shows open flat and in book pose, and hides
            // closed, in tent, in laptop pose and in Split View, with no code of ours.
            ArrangementView {
                HomeView(me: me, babyID: babyID, undo: $undo)
                    .environment(\.secondColumnShowing, secondColumnShowing)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { homeWidth = $0 }
            } secondary: {
                DayColumn(me: me, babyID: babyID, onUndo: { undo = $0 })
            }
            .arrangementViewStyle(.split.axes(.horizontal))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { arrangementWidth = $0 }
            // Home's "Bottles since midnight" line, in the path, so coming back at night clears it.
            .navigationDestination(for: BottlesThroughDayRequest.self) { BottlesThroughDayPage(request: $0) }
            // The bar shows the baby's name and its buttons, not a title. "Home" is still the
            // back button's name on the next screen.
            .navigationTitle("Home")
            .toolbar(removing: .title)
            .modifier(TopBar(settings: true, ask: true))
        }
    }

    /// Settings (and, in Feeding Dev, the tests) in the top bar, and the screens they open.
    private struct TopBar: ViewModifier {
        let settings: Bool
        /// Home's top bar alone has Ask (AI insights step 3, A11).
        var ask = false
        @State private var asking = UserDefaults.standard.string(forKey: "openScreen") == "ask"

        func body(content: Content) -> some View {
            content
                .toolbar {
                    if ask {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button { asking = true } label: {
                                Label("Ask", systemImage: "bubble.left.and.text.bubble.right")
                            }
                            .tint(Theme.text)
                            .accessibilityIdentifier("askButton")
                        }
                    }
                    if settings {
                        ToolbarItem(placement: .topBarTrailing) {
                            NavigationLink(value: Screen.settings) {
                                Label("Settings", systemImage: "gearshape")
                            }
                            .tint(Theme.text)
                        }
                    }
                    #if FEEDING_DEV
                    ToolbarItem(placement: .topBarLeading) {
                        NavigationLink(value: Screen.tests) {
                            Label("Tests", systemImage: "testtube.2")
                        }
                        .tint(Theme.text)
                    }
                    #endif
                    // Home's top bar has the baby's name and age (`13-calm-home.md`, CH4): plain
                    // words, not a button, so no glass behind them.
if ask {
                        ToolbarItem(placement: .topBarLeading) {
                            HomeTitle()
                        }
                        .sharedBackgroundVisibility(.hidden)
                    }
                }
                .navigationDestination(for: Screen.self) { screen in
                    switch screen {
                    case .settings: SettingsView()
                    #if FEEDING_DEV
                    case .tests: SpikeMenu()
                    #endif
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .sheet(isPresented: $asking) { QuestionsView() }
                // A Siri question, once Home is in front with no form open (AI insights step 4).
                .onChange(of: NotificationTaps.shared.askOpenRequests, initial: true) {
                    if ask, NotificationTaps.shared.takeAskOpen() { asking = true }
                }
        }
    }
}

#if FEEDING_DEV
/// The overnight alarm test watches from the app's first screen, as it did before the home screen.
struct AlarmSpikeHooks: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task { await AlarmSpikeStore.shared.observeAlarms() }
            .onChange(of: scenePhase, initial: true) { _, phase in
                guard phase == .active else { return }
                AlarmSpikeStore.shared.recordAppActive()
                Task { await AlarmSpikeStore.shared.collectDeliveredNotifications() }
            }
    }
}

/// Feeding Dev only: one screen opened straight away, for screenshots. Launch with
/// `-openScreen history`, `settings`, `graphs`, `duo`, `earlierFeed`, `pumping`, `editLastFeed`, `editLastSleep`,
/// `addFirst` (with `-firstTitle "First smile"` to fill What happened) or `firstPage` (with
/// `-firstID`, the sample first's ID; `sample-first-smile` by default, with `-sampleFirsts YES`),
/// or the move's two screens, `moveOut` and `moveIn` (`08-going-live.md`), or `getHelp`, `nhsPassages` and
/// `nhsPassage` (with `-passageID night-and-day`) from AI insights step 1, or `aiInsights` and `aiSees`
/// (Settings › AI insights and "What the AI sees") from step 2. `ask` (step 3) opens Home with Ask
/// open over it, with `-sampleQuestions` for made-up questions.
struct DevScreen: View {
    let name: String
    let me: MemberID
    let babyID: String

    var body: some View {
        switch name {
        case "history":
            NavigationStack { HistoryView() }
        case "settings":
            NavigationStack { SettingsView() }
        case "getHelp":
            NavigationStack { GetHelpNowView() }
        case "nhsPassages":
            NavigationStack { PassagesListView() }
        case "aiInsights":
            NavigationStack { InsightSettingsView() }
        case "aiSees":
            NavigationStack { InsightRequestView() }
        case "nhsPassage":
            // With `-passageID` (`urgent-help` by default).
            NavigationStack {
                PassageCheckView(passage: NHSPassages.passage(UserDefaults.standard.string(forKey: "passageID") ?? "")
                                 ?? NHSPassages.urgent)
            }
        case "graphs":
            NavigationStack { GraphsView() }
        case "whoDidWhat":
            // With `-share.range day` (or `week`, `fourWeeks`, `all`) and `-share.breastfeederAsked YES`.
            NavigationStack { WhoDidWhatPage() }
        case "graphPage":
            // With `-graphPage feeds` (or `bottles`, `gaps`, `breast`, `pumped`, `rhythm`, `asleep`,
            // `nappies`, `weight`) and `-graphPageDay 2` for two days back.
            let zone = AppModel.shared.store.data.householdSettings.timeZone
            let back = UserDefaults.standard.integer(forKey: "graphPageDay")
            NavigationStack {
                GraphPage(request: GraphPageRequest(
                    kind: GraphKind(rawValue: UserDefaults.standard.string(forKey: "graphPage") ?? "") ?? .feeds,
                    day: PlainDate(Date(), in: zone).adding(days: -back)))
            }
        case "bottles":
            // "Bottles through the day", with `-graphPageDay 1` for yesterday.
            let zone = AppModel.shared.store.data.householdSettings.timeZone
            let back = UserDefaults.standard.integer(forKey: "graphPageDay")
            NavigationStack {
                BottlesThroughDayPage(request: BottlesThroughDayRequest(
                    day: back > 0 ? PlainDate(Date(), in: zone).adding(days: -back) : nil))
            }
        case "visit":
            // "For the health visitor", with `-visit.range fortnight` (or `fromDate`, with
            // `-visit.from 2026-11-01`). Launch values can't be changed by the switch.
            NavigationStack { VisitSummaryPage() }
        case "duo":
            DuoPreview(me: me, babyID: babyID)
        case "journalDuo":
            OpenDuoPreview { JournalView(me: me, babyID: babyID) }
        case "timeOffDuo":
            OpenDuoPreview { TimeOffView(me: me) }
        case "pumping":
            EventEditor(mode: .newPump, me: me, babyID: babyID)
        case "addFirst":
            FirstEditor(mode: .new(title: UserDefaults.standard.string(forKey: "firstTitle")), me: me, babyID: babyID) { _ in }
        case "editFirst":
            FirstEditor(mode: .edit(id: UserDefaults.standard.string(forKey: "firstID") ?? "sample-first-smile"), me: me,
                        babyID: babyID) { _ in }
        case "shareCard":
            ShareCardPreview(id: UserDefaults.standard.string(forKey: "firstID") ?? "sample-first-smile", babyID: babyID)
        case "export":
            ExportView(babyID: babyID)
        case "pumpFinish":
            // Finish's amounts for the running pump: with `-samplePumpRunning both` (or `left`, `right`).
            PumpFinishSheet(pumpID: AppModel.shared.store.data.pumpsInProgress(babyID: babyID, now: Date()).last?.id ?? "",
                            me: me, babyID: babyID)
        case "keepsake":
            // With `-journal.bookTheme garden` (or `plain`, `stars`, `clouds`, `sea`).
            KeepsakeBookView(babyID: babyID)
        case "keepsakePage":
            // One page of the book at full size, with `-keepsakePage 1` (0 is the front page).
            KeepsakePagePreview(babyID: babyID, index: UserDefaults.standard.integer(forKey: "keepsakePage"))
        case "moveOut":
            NavigationStack { MoveOutScreen() }
        case "moveIn":
            NavigationStack { MoveInScreen() }
        case "firstsList":
            NavigationStack { FirstsListView(me: me, babyID: babyID) }
        case "firstPage":
            NavigationStack {
                FirstPage(id: UserDefaults.standard.string(forKey: "firstID") ?? "sample-first-smile", me: me, babyID: babyID)
            }
        case "editLastSleep":
            // The last sleep that has ended, for its "Settled by" and "Got up".
            let last = AppModel.shared.store.data.visibleSnapshots(babyID: babyID)
                .filter { $0.event.kind == .sleep && $0.event.endedAt != nil && $0.event.babyID == babyID }
                .max { $0.event.startedAt < $1.event.startedAt }
            CareEditor(mode: .edit(id: last?.id ?? ""), me: me, babyID: babyID)
        case "editLastFeed":
            let last = AppModel.shared.store.data.visibleSnapshots(babyID: babyID)
                .filter { $0.event.isLiveFeed && $0.event.babyID == babyID }
                .max { $0.event.startedAt < $1.event.startedAt }
            EventEditor(mode: last.map { .edit(id: $0.id) } ?? .newFeed, me: me, babyID: babyID)
        default:
            EventEditor(mode: .newFeed, me: me, babyID: babyID)
        }
    }
}

/// Feeding Dev only: the two columns as the unfolded Duo shows them, drawn at the size measured on
/// a real Duo open flat (951 x 669 pt, less the 84 pt side bar and the 82 pt top inset, with the
/// 34 pt bottom inset kept clear as there), shrunk to fit this screen. The simulator can't unfold a
/// Duo by command, so this is for screenshots; the real split comes from `ArrangementView`.
struct DuoPreview: View {
    let me: MemberID
    let babyID: String
    @State private var undo: UndoAction?

    var body: some View {
        let size = CGSize(width: 867, height: 587)
        GeometryReader { proxy in
            let scale = proxy.size.width / size.width
            HStack(spacing: 0) {
                HomeView(me: me, babyID: babyID, undo: $undo)
                    .environment(\.secondColumnShowing, true)
                    .frame(width: size.width / 2)
                DayColumn(me: me, babyID: babyID, onUndo: { undo = $0 })
                    .frame(width: size.width / 2)
            }
            .safeAreaPadding(.bottom, 34)
            .environment(\.previewHidesSyncProblem, true)
            .frame(width: size.width, height: size.height)
            .scaleEffect(scale, anchor: .topLeading)
            // The shrunk picture's own footprint, from the top left.
            .frame(width: size.width * scale, height: size.height * scale, alignment: .topLeading)
        }
        .background(Theme.surface.ignoresSafeArea())
    }
}

/// Feeding Dev only: a tab as the unfolded Duo shows it (the Journal, design review D34; Time off),
/// at the measured open size, shrunk to fit, as `DuoPreview` does for Home. Each splits into its two
/// columns by itself at this width.
struct OpenDuoPreview<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        let size = CGSize(width: 867, height: 587)
        GeometryReader { proxy in
            let scale = proxy.size.width / size.width
            NavigationStack { content }
                .environment(\.horizontalSizeClass, .regular)
                .frame(width: size.width, height: size.height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: size.width * scale, height: size.height * scale, alignment: .topLeading)
        }
        .background(Theme.surface.ignoresSafeArea())
    }
}

/// Feeding Dev only: one page of the keepsake book, shrunk to fit, in the chosen theme.
struct KeepsakePagePreview: View {
    let babyID: String
    let index: Int

    var body: some View {
        let book = AppModel.shared.store.data.keepsakeBook(babyID: babyID)
        let pages = KeepsakePaper.plan(book, maxPages: index + 1)
        let files = MediaFiles.appGroup()
        let page = pages.indices.contains(index) ? pages[index] : pages[0]
        let images = Dictionary(page.photos.compactMap { photo -> (String, UIImage)? in
            guard let files, let image = UIImage(contentsOfFile: files.hasFile(photo.id) && !AppModel.shared.isVideo(photo.id)
                ? files.fileURL(photo.id).path : files.thumbnailURL(photo.id).path) else { return nil }
            return (photo.id, image)
        }, uniquingKeysWith: { a, _ in a })
        PaperThumbnail { KeepsakePageView(book: book, page: page, theme: KeepsakeChoice().theme, images: images) }
            .padding(12)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color.gray.opacity(0.3).ignoresSafeArea())
    }
}

/// Feeding Dev only: a first's share card (design review D25), shrunk to fit, for screenshots.
struct ShareCardPreview: View {
    let id: String
    let babyID: String
    @State private var card: UIImage?

    var body: some View {
        Group {
            if let card {
                Image(uiImage: card).resizable().scaledToFit()
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.gray.opacity(0.3).ignoresSafeArea())
        .task {
            let data = AppModel.shared.store.data
            guard let first = data.events[id]?.snapshot, let details = first.payload?.milestone,
                  let photo = details.media.first, let files = MediaFiles.appGroup() else { return }
            let day = PlainDate(first.event.startedAt, in: data.householdSettings.timeZone)
            let age = data.birthDate(babyID: babyID).flatMap { BabyAge(on: day, birthDate: $0) }?.words
            let share = FirstCardShare(photoURL: files.fileURL(photo), title: details.title, age: age)
            card = (try? await share.jpeg()).flatMap(UIImage.init(data:))
        }
    }
}

/// Feeding Dev only: the Phase 0 tests on real phones, and the sync test.
struct SpikeMenu: View {
    var body: some View {
        List {
            Section {
                NavigationLink("Household sync test (two phones)") { HouseholdDebugView() }
                NavigationLink("Alarm test (overnight)") { AlarmSpikeView() }
                NavigationLink("Duo fold test") { FoldSpikeView() }
                NavigationLink("Design pieces (both looks)") { DesignGalleryView() }
                NavigationLink("AI connection test") { AIConnectionCheckView() }
            } header: {
                Text("Tests")
            } footer: {
                Text("Test Log only. These screens never appear in the real app.")
            }
        }
        .navigationTitle("Tests")
    }
}
#endif
