import FeedingCore
import Foundation

/// The Journal's words (`docs/planning/07-milestones-journal.md`, design review). A parent reads
/// "first", never "milestone" (D32). Facts only: never a typical age, never "late" or "early".
enum JournalText {
    /// The ideas under "What happened" and on the empty Journal (D38): everyday firsts, in this
    /// order every time, never marked done.
    static let ideas = ["First bath", "First laugh", "First smile", "First trip out", "First word",
                        "Grabbed a finger", "Rolled over", "Slept through"]

    static let addAFirst = "Add a first"
    static let emptyLine = "Each first you add goes on this line, with the baby's age."
    static let onItsWay = "On its way"
    static let onlyOnThisPhone = "Only on this iPhone"

    /// Why a photo or video is still only on this phone, and what to do (design review D10).
    static func onlyHereReason(_ pause: MediaPause?) -> String {
        switch pause {
        case nil:
            "It hasn't reached iCloud yet, so the other phone can't see it. It will go by itself when this iPhone is online."
        case .allowanceFull:
            "The household's photo allowance is full, so it stays on this iPhone. The words still go. Raise the allowance in Settings, or delete photos."
        case .iCloudFull:
            "The iCloud storage of the household's owner is full, so it stays on this iPhone. Feeds still go. It will go once there is space in iCloud."
        case .notSharedYet:
            "Photo sharing isn't ready on this iPhone yet. It will go by itself once it is."
        case .refused:
            "iCloud didn't take it. This iPhone will try again the next time the app opens."
        }
    }
    static let deleteQuestion = "Delete this first?"
    static let deleteWarning = "Its photos and videos will be removed from both phones for good once Undo ends."

    /// A video that couldn't be made smaller after Save (D16).
    static let videoNotAdded = "A video couldn't be added"

    /// A first shared with no photo (D11): "First smile · 8 weeks", or the title alone.
    static func shareLine(title: String, age: String?) -> String {
        age.map { "\(title) · \($0)" } ?? title
    }

    /// The Export screen's words for each state (design review D12; the privacy note is D17).
    static func export(_ state: JournalExporter.State) -> (heading: String, detail: String?) {
        switch state {
        case .ready:
            ("One file with every first",
             "This file holds every photo and video. Keep it somewhere private. It carries on if you lock the iPhone.")
        case .gettingPhotos(let done, let total):
            ("Getting photos: \(done) of \(total)", "It carries on if you lock the iPhone.")
        case .packing:
            ("Packing the file", nil)
        case .done(_, let leftOut) where leftOut > 0:
            ("The file is ready",
             "It leaves out \(leftOut == 1 ? "1 photo" : "\(leftOut) photos"), and its list says which. Keep it somewhere private. It stays here until you close this screen.")
        case .done:
            ("The file is ready", "This file holds every photo and video. Keep it somewhere private. It stays here until you close this screen.")
        case .missing(let titles):
            ("\(titles.count == 1 ? "A photo" : "Photos") couldn't be fetched",
             "From \(titles.count == 1 ? "this first" : "these firsts"). Check the connection and try again, or save the file without \(titles.count == 1 ? "it" : "them").")
        case .stopped:
            ("The export stopped before it finished", "Nothing was kept. Try again.")
        case .noSpace:
            ("Not enough space on this iPhone", "The export needs room for the photos and the file, and some space is always kept free for feeds.")
        }
    }

    /// "Save without these 3", or "Save without this one".
    static func saveWithout(_ count: Int) -> String {
        count == 1 ? "Save without this one" : "Save without these \(count)"
    }

    /// The keepsake book screen's words for each state (`docs/planning/19-keepsake-book.md`).
    static func book(_ state: JournalExporter.State) -> (heading: String, detail: String?) {
        switch state {
        case .ready:
            ("One page for each first",
             "Oldest first, with a front page. Print it at home, or take it to any print shop. It holds your photos and notes: keep it somewhere private. It carries on if you lock the iPhone.")
        case .gettingPhotos(let done, let total):
            ("Getting photos: \(done) of \(total)", "It carries on if you lock the iPhone.")
        case .packing:
            ("Making the book", nil)
        case .done(_, let leftOut) where leftOut > 0:
            ("The book is ready",
             "It leaves out \(leftOut == 1 ? "1 photo" : "\(leftOut) photos") that weren't on this iPhone. Save it to Files, print it, or send it to a print shop. It stays here until you close this screen.")
        case .done:
            ("The book is ready", "Save it to Files, print it, or send it to a print shop. It stays here until you close this screen.")
        case .missing(let titles):
            ("\(titles.count == 1 ? "A photo" : "Photos") couldn't be fetched",
             "From \(titles.count == 1 ? "this first" : "these firsts"). Check the connection and try again, or make the book without \(titles.count == 1 ? "it" : "them").")
        case .stopped:
            ("The book stopped before it finished", "Nothing was kept. Try again.")
        case .noSpace:
            ("Not enough space on this iPhone", "The book needs room for the photos and the file, and some space is always kept free for feeds.")
        }
    }

    /// "Make it without these 3", or "Make it without this one".
    static func makeWithout(_ count: Int) -> String {
        count == 1 ? "Make it without this one" : "Make it without these \(count)"
    }

    /// The notice on the other phone when a first is logged (X1, D8): facts only, no photo.
    static func newFirstNotice(name: String, title: String?) -> String {
        guard let title, !title.isEmpty else { return "\(name) logged a first" }
        return "\(name) logged a first: \(title)"
    }

    /// "30 Oct", with the year when it isn't this year (D31).
    static func date(_ day: PlainDate, today: PlainDate) -> String {
        FirstsListRow.words(day, withYear: day.year != today.year)
    }

    /// A group's heading on the line: the baby's age ("8 weeks", "Day of birth"), or with no
    /// birth date, the month ("October 2026").
    static func heading(_ group: JournalGroup) -> String {
        switch group {
        case .age(let age): return age.words
        case .month(let year, let month):
            let names = ["January", "February", "March", "April", "May", "June", "July", "August", "September",
                         "October", "November", "December"]
            return "\(names[month - 1]) \(year)"
        }
    }

    /// "6 weeks · 30 Oct" on a first's page; the date alone with no birth date.
    static func ageAndDate(age: BabyAge?, day: PlainDate, today: PlainDate) -> String {
        [age?.words, date(day, today: today)].compactMap { $0 }.joined(separator: " · ")
    }

    /// What VoiceOver reads for a first on the line (D35): "First smile, 6 weeks, 30 October,
    /// 1 photo, logged by Sam".
    static func spoken(title: String, age: BabyAge?, day: PlainDate, items: Int, by name: String?, status: String?) -> String {
        let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September",
                      "October", "November", "December"]
        var parts = [title]
        if let age { parts.append(age.words) }
        parts.append("\(day.day) \(months[day.month - 1]) \(day.year)")
        if items > 0 { parts.append(items == 1 ? "1 photo" : "\(items) photos") }
        if let name { parts.append("logged by \(name)") }
        if let status { parts.append(status) }
        return parts.joined(separator: ", ")
    }

    /// The Undo bar's words (D15).
    static func added(_ title: String) -> String { "\(title) added" }
    static func deleted(_ title: String) -> String { "\(title) deleted" }
    static let photoRemoved = "Photo removed"

    /// Why a date is refused, in the parents' words.
    static func refusal(_ problem: MilestoneDateProblem, today: PlainDate) -> String {
        switch problem {
        case .inFuture: return "That time hasn't come yet."
        case .beforeBirth(let birth): return "That's before the birth date (\(date(birth, today: today)))."
        }
    }

    /// "74 / 80": shown near a limit only.
    static func count(_ text: String, limit: Int) -> String? {
        let used = text.count
        guard used >= limit - limit / 10 else { return nil }
        return "\(used.formatted()) / \(limit.formatted())"
    }

    /// "312 MB", "1 GB", as iPhone counts storage.
    static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    /// What a photo picked from the phone couldn't do.
    static func refusal(_ refusal: MediaStore.Refusal) -> String {
        switch refusal {
        case .unreadablePhoto: "This photo couldn't be added."
        case .unreadableVideo: "This video couldn't be added."
        case .notEnoughSpace: "Not enough space on this iPhone."
        }
    }
}
