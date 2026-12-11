import CloudKit
import Foundation

/// A short log of what sync did, kept in the App Group's `Library/Caches`, so it can be copied off
/// a real phone without asking the parents for screenshots:
///
///     xcrun devicectl device copy from --device <id> --domain-type appGroupDataContainer \
///       --domain-identifier group.com.tracker.feeding \
///       --source Library/Caches/sync-log.txt --destination sync-log.txt
///
/// (`group.com.tracker.feeding.dev` for Feeding Dev.) It stays on the phone: it is never sent
/// anywhere and is not in a backup.
///
/// - `note`, in both apps: when this phone looked, how many records went each way, and error
///   numbers. Never a record's name or kind, a person, or anything about a feed (the parents'
///   choice, 11 Dec 2026, `25-sync-fixes.md`).
/// - `add`, in Feeding Dev only: record types, record names and whole errors as well.
@MainActor
enum SyncLog {
    private static let maxLines = 600
    /// One at a time and off the main thread, so a line never holds up a tap or a wheel.
    private static let writer = DispatchQueue(label: "sync-log", qos: .utility)

    /// The phone's own time, as a parent says it: "2026-12-11 10:00:03+0000".
    private static var stamp: Date.ISO8601FormatStyle {
        Date.ISO8601FormatStyle(dateSeparator: .dash, dateTimeSeparator: .space, timeZoneSeparator: .omitted, timeZone: .current)
    }

    static func add(_ line: String) {
        #if FEEDING_DEV
        write(line)
        #endif
    }

    static func note(_ line: String) { write(line) }

    /// An error as its number only. Its own text can hold a record's name, or the record itself.
    nonisolated static func words(_ error: any Error) -> String {
        if error is CancellationError { return "stopped" }
        guard let error = error as? CKError else {
            let error = error as NSError
            return "\(error.domain) \(error.code)"
        }
        var words = "iCloud error \(error.code.rawValue)"
        let parts = (error.partialErrorsByItemID ?? [:]).values.compactMap { ($0 as? CKError)?.code.rawValue }
        if !parts.isEmpty { words += " \(Set(parts).sorted())" }
        if let wait = error.retryAfterSeconds { words += ", wait \(Int(wait)) s" }
        return words
    }

    private static func write(_ line: String) {
        guard let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConfig.appGroupID)?
            .appendingPathComponent("Library/Caches", isDirectory: true) else { return }
        let dated = "\(Date().formatted(Self.stamp)) \(line)"
        let most = maxLines
        writer.async {
            let url = folder.appendingPathComponent("sync-log.txt")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var lines = (try? String(contentsOf: url, encoding: .utf8))?
                .split(separator: "\n").map(String.init) ?? []
            lines.append(dated)
            if lines.count > most { lines.removeFirst(lines.count - most) }
            try? Data((lines.joined(separator: "\n") + "\n").utf8)
                .write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
}
