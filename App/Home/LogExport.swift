import FeedingCore
import SwiftUI
import UniformTypeIdentifiers

// The whole log as a spreadsheet (Parent A, 28 Nov 2026, `docs/planning/17-whole-log-export.md`):
// History's share button makes one CSV file of every entry, made when the share sheet asks for it,
// in the exports folder, which goes at the next launch. The lines come from `logExportCSV`.

/// The file, for the share sheet. Nothing is worked out while History draws: when the share sheet
/// asks, the household is copied once on the main actor, and the file's name and lines are both
/// made from that copy, away from the screen (Codex review, 7 and 8).
struct LogExportFile: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { _ in
            let request = await MainActor.run { LogExportRequest.now() }
            return SentTransferredFile(try LogExportFile.write(csv: request.csv(), named: request.fileName))
        }
    }

    /// Writes the file whole (a byte order mark first, so Excel reads it as UTF-8), with complete
    /// protection, in a folder of its own that is removed if the write fails (Codex review, 9).
    static func write(csv: String, named fileName: String) throws -> URL {
        let folder = MediaStore.exportsFolder.appendingPathComponent("log-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(fileName)
        do {
            try Data(("\u{FEFF}" + csv).utf8).write(to: file, options: [.atomic, .completeFileProtection])
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        return file
    }
}

/// One moment's copy of what the file needs.
struct LogExportRequest: Sendable {
    let data: HouseholdData
    let babyID: String
    let babyName: String
    let names: [MemberID: String]
    let at: Date

    @MainActor
    static func now() -> LogExportRequest {
        let model = AppModel.shared
        return LogExportRequest(data: model.store.data, babyID: model.baby?.name ?? "", babyName: model.babyDetails?.name ?? "",
                                names: model.memberNames, at: Date())
    }

    var fileName: String {
        let zone = data.householdSettings.timeZone
        return LogExportText.fileName(name: babyName, today: PlainDate(at, in: zone), zone: zone)
    }

    /// Every entry History shows, as it shows them: the copy of an entry logged on both phones left
    /// out, and who did each as History says.
    func csv() -> String {
        let who = data.whoDidIt(babyID: babyID, now: at)
        return logExportCSV(data.visibleSnapshots(babyID: babyID), babyID: babyID, timeZone: data.householdSettings.timeZone,
                            names: names, doneBy: { who.doneBy($0)?.member })
    }
}

/// History's share button: "Export the whole log".
struct LogExportButton: View {
    var body: some View {
        ShareLink(item: LogExportFile(), preview: SharePreview(LogExportText.previewTitle)) {
            Image(systemName: "square.and.arrow.up")
        }
        .accessibilityLabel(LogExportText.shareLabel)
        .accessibilityIdentifier("logExport")
    }
}

enum LogExportText {
    static let shareLabel = "Export the whole log as a spreadsheet"
    static let previewTitle = "The whole log, as a spreadsheet"

    /// "Baby, whole log to 28 Nov 2026.csv", or "Little Log, …" with no name. Only the name is made
    /// safe and shortened, so a long name never cuts the date off (Codex review, 7).
    static func fileName(name: String, today: PlainDate, zone: TimeZone) -> String {
        let who = name.isEmpty ? "Little Log" : HouseholdData.safeName(String(name.prefix(40)))
        return "\(who), whole log to \(VisitText.dayWords(today, zone: zone, weekday: false, year: true)).csv"
    }
}
