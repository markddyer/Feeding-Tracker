import FeedingCore
import Foundation
import UserNotifications

/// Tells a parent about time off with an ordinary notification (`docs/planning/26-time-off.md`, TO3
/// B): the other parent's ask, their answer, time off they gave, and agreed time off they removed.
/// Never an alarm, never Time Sensitive, and silent at night.
///
/// Like `NightAskNotifier`: the phone works out the news from its own data whenever data arrives,
/// and keeps a note of what it told, so each is told once.
@MainActor
final class TimeOffNotifier {
    private let defaults: UserDefaults
    private static let toldKey = "timeOffNewsTold"

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    private var told: [String] {
        get { defaults.stringArray(forKey: Self.toldKey) ?? [] }
        set { defaults.set(Array(newValue.suffix(200)), forKey: Self.toldKey) }
    }

    func update(data: HouseholdData, me: MemberID?, names: [MemberID: String], now: Date = Date()) async {
        guard let me else { return }
        let news = data.timeOffNews(me: me, now: now)
        let center = UNUserNotificationCenter.current()

        // An ask that is answered, changed, removed or over leaves the lock screen.
        let open = Set(news.filter { if case .asked = $0 { true } else { false } }.map(\.id))
        let closed = told.filter { $0.hasSuffix("-asked") && !open.contains($0) }
        if !closed.isEmpty { center.removeDeliveredNotifications(withIdentifiers: closed) }

        let new = Self.toTell(news, told: told, me: me)
        // Noted before sending, so two updates close together can't send one twice.
        let unseen = news.map(\.id).filter { !told.contains($0) }
        guard !unseen.isEmpty else { return }
        told += unseen
        // Feeding Dev with its notices off (G4): noted as told, so nothing old arrives later.
        guard !AppConfig.alertsOff else { return }
        let settings = data.householdSettings
        let isNight = if case .night = settings.dayHours.period(at: now, in: settings.timeZone) { true } else { false }
        let other = names.keys.sorted().first { $0 != me }
        for item in new {
            let text = TimeOffText.notice(item, name: other.flatMap { names[$0] } ?? "The other parent",
                                          today: PlainDate(now, in: settings.timeZone), in: settings.timeZone)
            let content = UNMutableNotificationContent()
            content.title = text.title
            content.body = text.body
            content.sound = isNight ? nil : .default
            content.interruptionLevel = isNight ? .passive : .active
            content.threadIdentifier = "timeOff"
            do {
                try await center.add(UNNotificationRequest(identifier: item.id, content: content, trigger: nil))
            } catch {
                // Not sent: told again at the next change, while it is still news.
                told.removeAll { $0 == item.id }
            }
        }
    }

    /// The news not told yet. Time off given and taken back before this phone heard of it is not
    /// told as removed: there was nothing to take back.
    static func toTell(_ news: [TimeOffNews], told: [String], me: MemberID) -> [TimeOffNews] {
        news.filter { item in
            guard !told.contains(item.id) else { return false }
            if case .removed(let off) = item, off.member == me, !off.asks, off.setBy != me {
                // Told of it at any time it was set to: it can move, and then go, while this phone is away.
                return told.contains { TimeOffNews.entryID($0) == off.id }
            }
            return true
        }
    }
}
