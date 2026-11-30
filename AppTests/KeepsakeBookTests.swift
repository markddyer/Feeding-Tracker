import AVFoundation
import FeedingCore
import Foundation
import ImageIO
import PDFKit
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import FeedingDev

/// The keepsake book (`docs/planning/19-keepsake-book.md`): real books made in every theme.
@Suite("Keepsake book")
@MainActor
struct KeepsakeBookTests {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("keepsake-\(UUID().uuidString)")

    func files() throws -> MediaFiles {
        let files = MediaFiles(folder: folder.appendingPathComponent("Media"))
        try FileManager.default.createDirectory(at: files.folder, withIntermediateDirectories: true)
        return files
    }

    /// A photo with a place in it, as a phone camera writes one, kept as item `id`.
    func keepPhoto(_ id: String, in files: MediaFiles, width: Int = 1600, height: Int = 1200) throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            UIColor.systemOrange.setFill()
            context.fill(CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))
        }
        let url = folder.appendingPathComponent("\(id).jpg")
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        let gps: [CFString: Any] = [kCGImagePropertyGPSLatitude: 51.5, kCGImagePropertyGPSLatitudeRef: "N",
                                    kCGImagePropertyGPSLongitude: 0.12, kCGImagePropertyGPSLongitudeRef: "W"]
        CGImageDestinationAddImage(destination, try #require(image.cgImage), [kCGImagePropertyGPSDictionary: gps] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        try files.keepFile(from: url, for: id)
    }

    /// A short clip, kept as item `id`.
    func keepClip(_ id: String, in files: MediaFiles) async throws {
        let url = folder.appendingPathComponent("\(id).mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 240,
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 240,
        ])
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<10 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, try #require(adaptor.pixelBufferPool), &buffer)
            let pixels = try #require(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            memset(CVPixelBufferGetBaseAddress(pixels), 120, CVPixelBufferGetDataSize(pixels))
            CVPixelBufferUnlockBaseAddress(pixels, [])
            adaptor.append(pixels, withPresentationTime: CMTime(value: Int64(frame), timescale: 10))
        }
        input.markAsFinished()
        await writer.finishWriting()
        try files.keepFile(from: url, for: id)
    }

    /// Three firsts: three photos, no photo, and a video.
    func book(note: String = "A proper smile at last, not wind.", cover: String? = "m1") -> KeepsakeBook {
        KeepsakeBook(name: "Robin", bornLine: "Born 7 Sep 2026 · 3 firsts", coverMedia: cover, coverCrop: .middle, firsts: [
            .init(id: "a", title: "First smile", dateLine: "6 weeks · 19 Oct 2026", note: note, media: ["m1", "m2", "m3"],
                  crops: ["m2": MediaCrop(x: 0.1, y: 0.5)]),
            .init(id: "b", title: "Slept through", dateLine: "9 weeks · 9 Nov 2026", note: "Seven hours in one go.", media: [], crops: [:]),
            .init(id: "c", title: "First bath", dateLine: "10 weeks · 16 Nov 2026", note: "", media: ["v1"], crops: [:]),
        ])
    }

    func make(_ book: KeepsakeBook, theme: KeepsakeTheme, files: MediaFiles) async throws -> URL {
        let url = folder.appendingPathComponent("\(theme.rawValue).pdf")
        try await KeepsakePaper.write(book, theme: theme, files: files, isVideo: { $0.hasPrefix("v") }, to: url) { _, _ in }
        return url
    }

    /// KB1 to KB3: a front page and a page for each first, in every theme, A4, with the words as
    /// real text and the photos as small JPEGs.
    @Test func everyThemeMakesAFrontPageAndAPageForEachFirst() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = try files()
        for id in ["m1", "m2", "m3"] { try keepPhoto(id, in: files) }
        try await keepClip("v1", in: files)
        for theme in KeepsakeTheme.allCases {
            let url = try await make(book(), theme: theme, files: files)
            let document = try #require(PDFDocument(url: url))
            #expect(document.pageCount == 4, "\(theme)")
            for index in 0..<document.pageCount {
                let page = try #require(document.page(at: index))
                #expect(page.bounds(for: .mediaBox).size == CGSize(width: 595, height: 842))
            }
            let front = try #require(document.page(at: 0)?.string)
            #expect(front.contains("Robin") && front.contains("Firsts") && front.contains("Born 7 Sep 2026 · 3 firsts"), "\(theme)")
            let smile = try #require(document.page(at: 1)?.string)
            #expect(smile.contains("First smile") && smile.contains("6 weeks · 19 Oct 2026") && smile.contains("A proper smile"))
            let slept = try #require(document.page(at: 2)?.string)
            let bath = try #require(document.page(at: 3)?.string)
            #expect(slept.contains("Slept through"))
            #expect(bath.contains("First bath"))
            let data = try Data(contentsOf: url)
            // To look at the pages: TEST_RUNNER_KEEPSAKE_PDF_OUT=<folder> keeps a copy of each book.
            if let out = ProcessInfo.processInfo.environment["KEEPSAKE_PDF_OUT"] {
                try? data.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(theme.rawValue).pdf"))
            }
            // The test's flat pictures say little about a real book's size; this only shows that
            // the pictures go in as JPEGs at print size, never as raw pixels.
            #expect(data.count < 3_000_000, "\(theme): \(data.count) bytes")
            #expect(data.range(of: Data("/DCTDecode".utf8)) != nil, "\(theme): the photos are JPEGs")
        }
    }

    /// A photo in the book is a new picture at print size: no place, and no bigger than it needs.
    @Test func aPrintedPhotoHasNoPlaceAndIsCutToItsBox() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = try files()
        try keepPhoto("m1", in: files)
        let box = KeepsakeLayout.Box(x: 52, y: 400, width: 239.5, height: 180)
        let data = try #require(await KeepsakePaper.printable(file: files.fileURL("m1"), isVideo: false, box: box, crop: .middle))
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == 832)
        #expect(properties[kCGImagePropertyPixelHeight] as? Int == 624)
        // A wide box from a 4:3 photo: its full width, cut top and bottom.
        let wide = try #require(await KeepsakePaper.printable(file: files.fileURL("m1"), isVideo: false,
                                                              box: .init(x: 52, y: 160, width: 491, height: 230), crop: .middle))
        let wideSource = try #require(CGImageSourceCreateWithData(wide as CFData, nil))
        let wideProperties = try #require(CGImageSourceCopyPropertiesAtIndex(wideSource, 0, nil) as? [CFString: Any])
        #expect(wideProperties[kCGImagePropertyPixelWidth] as? Int == 1600)
        #expect(wideProperties[kCGImagePropertyPixelHeight] as? Int == 750)
    }

    @Test func aVideoGivesItsFirstFrame() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = try files()
        try await keepClip("v1", in: files)
        let data = await KeepsakePaper.printable(file: files.fileURL("v1"), isVideo: true,
                                                 box: .init(x: 52, y: 160, width: 491, height: 368), crop: .middle)
        #expect(data.flatMap(UIImage.init(data:)) != nil)
    }

    /// A long note goes on to the next page, word for word; the next page says "continued".
    @Test func aLongNoteGoesOnToTheNextPage() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let note = Array(repeating: "We sang the silly bath song again and again, and each time came the smile.", count: 70)
            .joined(separator: " ")
        let pages = KeepsakePaper.plan(book(note: note))
        let smile = pages.filter { $0.kind == .first(0) }
        #expect(smile.count >= 2)
        #expect(smile.dropFirst().allSatisfy { $0.continued })
        #expect(smile.map(\.note).joined(separator: " ") == note)
        #expect(smile.dropFirst().allSatisfy { $0.photos.isEmpty })
        for page in smile {
            let height = KeepsakePaper.measure(KeepsakeNote(text: page.note), width: KeepsakePaper.noteWidth)
            #expect(page.noteTop + height <= KeepsakeLayout.footTop + 0.5, "the note stays above the foot")
        }
        // Page numbers run on, and the front page has none.
        #expect(pages[0].number == nil)
        #expect(pages.dropFirst().map(\.number) == Array(1...(pages.count - 1)).map { Optional($0) })

        let files = try files()
        for id in ["m1", "m2", "m3"] { try keepPhoto(id, in: files) }
        try await keepClip("v1", in: files)
        let url = try await make(book(note: note), theme: .garden, files: files)
        let document = try #require(PDFDocument(url: url))
        #expect(document.pageCount == pages.count)
        let second = try #require(document.page(at: 2)?.string)
        #expect(second.contains("continued"))
    }

    /// A first with no photo gets its theme's big drawing; with no photo at all, so does the
    /// front page. A page with photos has none.
    @Test func aPageWithNoPhotoGetsTheBigDrawing() {
        let pages = KeepsakePaper.plan(book(cover: nil))
        #expect(pages[0].hero != nil && pages[0].photos.isEmpty)
        #expect(pages[1].hero == nil && pages[1].photos.count == 3)
        let noPhoto = pages[2]
        #expect(noPhoto.photos.isEmpty)
        let hero = noPhoto.hero
        #expect(hero != nil)
        #expect(hero?.maxY == KeepsakeArt.panel.maxY, "the big drawing grows from the foot of the page")
        #expect(hero.map { Double($0.height) } == KeepsakePaper.heroHeight, "always at the size it was drawn for")
        #expect((hero?.minY ?? 0) > noPhoto.noteTop)
        // A longer note leaves no room for the whole drawing: the page gets the small foot drawings.
        var long = book(cover: nil)
        long.firsts[1].note = Array(repeating: "Seven hours in one go, and we both woke up worried.", count: 24).joined(separator: " ")
        let crowded = KeepsakePaper.plan(long).first { $0.kind == .first(1) }
        #expect(crowded?.hero == nil)
        #expect(pages[3].hero == nil && pages[3].photos.count == 1)
        #expect(KeepsakePaper.plan(book())[0].photos.map(\.id) == ["m1"])
    }

    /// A note with no spaces (a list on separate lines), and one very long word, still go on to
    /// the next page and stay above the foot; nothing is lost.
    @Test func aNoteWithoutSpacesStillGoesOnToTheNextPage() {
        let list = (1...70).map { "Word\($0)" }.joined(separator: "\n")
        let link = String(repeating: "abcdefghij", count: 400)
        for note in [list, link] {
            var long = book()
            long.firsts[1].note = note
            let pages = KeepsakePaper.plan(long).filter { $0.kind == .first(1) }
            #expect(pages.count >= 2)
            for page in pages {
                let height = KeepsakePaper.measure(KeepsakeNote(text: page.note), width: KeepsakePaper.noteWidth)
                #expect(page.noteTop + height <= KeepsakeLayout.footTop + 0.5, "the note stays above the foot")
                #expect(!page.note.isEmpty)
            }
            let kept = pages.map(\.note).joined().filter { !$0.isWhitespace }
            #expect(kept == note.filter { !$0.isWhitespace }, "every character is kept")
        }
    }

    /// The screen's preview is the front page and the first page only, however long the first note.
    @Test func thePreviewIsTwoPages() {
        let note = Array(repeating: "We sang the silly bath song again and again.", count: 150).joined(separator: " ")
        #expect(KeepsakePaper.plan(book(note: note), maxPages: 2).count == 2)
    }

    /// A very long title wraps, and the photos under it get shorter rather than run into the foot.
    @Test func aLongTitleKeepsThePhotosAboveTheFoot() {
        var long = book()
        long.firsts[0].title = String(repeating: "Rolled over and back again ", count: 3).trimmingCharacters(in: .whitespaces)
        let page = KeepsakePaper.plan(long)[1]
        #expect(page.photos.count == 3)
        #expect(page.photos.allSatisfy { $0.box.maxY < KeepsakeLayout.footTop })
        #expect(page.photos.allSatisfy { $0.box.y >= KeepsakeLayout.photosTop })
    }

    /// Every theme's drawings stay off the words and photos: inside the coloured page, and on a
    /// first's page only in the top right corner and the foot.
    @Test func theDrawingsStayInTheirPlaces() {
        let column = CGRect(x: KeepsakeLayout.margin, y: KeepsakeLayout.photosTop,
                            width: KeepsakeLayout.contentWidth, height: KeepsakeLayout.footTop - KeepsakeLayout.photosTop)
        let header = CGRect(x: KeepsakeLayout.margin, y: KeepsakePaper.titleTop, width: KeepsakeLayout.headerWidth, height: 60)
        let coverText = CGRect(x: KeepsakeLayout.margin, y: KeepsakePaper.coverBox.maxY + 20, width: KeepsakePaper.coverTextWidth, height: 140)
        let coverPhoto = CGRect(x: KeepsakePaper.coverBox.x, y: KeepsakePaper.coverBox.y, width: KeepsakePaper.coverBox.width,
                                height: KeepsakePaper.coverBox.height)
        let page = KeepsakeArt.panel.insetBy(dx: -1, dy: -1)
        // The page number, in the middle of the foot.
        let folio = CGRect(x: 262, y: 762, width: 71, height: 24)
        let firstHero = CGRect(x: KeepsakeLayout.margin, y: KeepsakeArt.panel.maxY - KeepsakePaper.heroHeight,
                               width: KeepsakeLayout.contentWidth, height: KeepsakePaper.heroHeight)
        for theme in KeepsakeTheme.allCases {
            for mark in theme.pageFoot + theme.hero(firstHero) {
                #expect(!mark.path.boundingRect.intersects(folio), "\(theme): a drawing at \(mark.path.boundingRect) is on the page number")
            }
            // The big drawing stays in its box, on a first's page and on a front page with no
            // photo (the sea's waves run the page's width, but nothing rises above the box).
            for box in [firstHero, coverPhoto] {
                for mark in theme.hero(box) {
                    let bounds = mark.path.boundingRect
                    let allowed = theme == .sea ? CGRect(x: page.minX, y: box.minY - 1, width: page.width, height: box.height + 2)
                                                : box.insetBy(dx: -1, dy: -1)
                    #expect(allowed.contains(bounds), "\(theme): a big drawing's part at \(bounds) is outside \(box)")
                }
            }
            for mark in theme.pageTop + theme.pageFoot {
                let bounds = mark.path.boundingRect
                #expect(!bounds.intersects(column.insetBy(dx: 1, dy: 1)), "\(theme): a drawing at \(bounds) is in the column")
                #expect(!bounds.intersects(header), "\(theme): a drawing at \(bounds) is on the title")
            }
            for mark in theme.cover {
                let bounds = mark.path.boundingRect
                #expect(!bounds.intersects(coverPhoto), "\(theme): a drawing at \(bounds) is on the front page's photo")
                #expect(!bounds.intersects(coverText), "\(theme): a drawing at \(bounds) is on the name")
            }
            for mark in theme.pageTop + theme.cover where theme != .garden {
                // Clouds and the rest stay whole inside the coloured page (the garden's plants
                // grow from its foot on purpose).
                #expect(page.contains(mark.path.boundingRect), "\(theme): a drawing at \(mark.path.boundingRect) is cut off")
            }
        }
    }

    /// The book's words for each state: facts only, "first", never "milestone".
    @Test func eachBookStateSaysWhatIsHappening() {
        #expect(JournalText.book(.ready).heading == "One page for each first")
        #expect(JournalText.book(.packing).heading == "Making the book")
        #expect(JournalText.book(.done(URL(fileURLWithPath: "/x.pdf"), leftOut: 2)).detail?.hasPrefix("It leaves out 2 photos") == true)
        #expect(JournalText.makeWithout(1) == "Make it without this one")
        #expect(JournalText.makeWithout(3) == "Make it without these 3")
        let states: [JournalExporter.State] = [.ready, .gettingPhotos(done: 1, total: 2), .packing,
                                               .done(URL(fileURLWithPath: "/x.pdf"), leftOut: 0), .missing(["A"]), .stopped, .noSpace]
        for state in states {
            let words = JournalText.book(state)
            let all = (words.heading + " " + (words.detail ?? "")).lowercased()
            for banned in ["milestone", "due", "missed", "should"] { #expect(!all.contains(banned), "\(state): \(banned)") }
        }
    }

    /// The book uses the export's steps, with its own saved state, so a notice about one never
    /// reopens the other.
    @Test func theBookKeepsItsOwnState() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = try files()
        try keepPhoto("m1", in: files)
        let suite = "book-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let items: [JournalExportPlan.Item] = [.init(mediaID: "m1", title: "First smile", fileName: "m1"),
                                               .init(mediaID: "m9", title: "First bath", fileName: "m9")]
        var made: Set<String>?
        let exporter = JournalExporter(sources: .init(
            plan: { leavingOut in JournalExportPlan(items: items.filter { !leavingOut.contains($0.mediaID) }, listText: "") },
            files: files, fetch: { _, _ in ["m9"] }, byteSizes: { [:] }, freeSpace: { 50_000_000_000 },
            useBackgroundTask: false, defaults: defaults,
            makeBook: { leavingOut, folder, progress in
                made = leavingOut
                progress(1, 1)
                let url = folder.appendingPathComponent("Robin's firsts.pdf")
                try Data("%PDF".utf8).write(to: url)
                return url
            }))
        #expect(exporter.isBook)
        exporter.start()
        for _ in 0..<500 where exporter.isWorking { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(exporter.state == .missing(["First bath"]))
        #expect(defaults.dictionary(forKey: "journal.bookResume") != nil)
        #expect(defaults.dictionary(forKey: "journal.exportResume") == nil)
        exporter.start(skippingMissing: true)
        for _ in 0..<500 where exporter.isWorking { try? await Task.sleep(for: .milliseconds(10)) }
        guard case .done(let file, let leftOut) = exporter.state else {
            Issue.record("not done: \(exporter.state)")
            return
        }
        #expect(file.pathExtension == "pdf")
        #expect(leftOut == 1)
        #expect(made == ["m9"])
        exporter.close()
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }
}
