import AVFoundation
import FeedingCore
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// The keepsake book's pages and its PDF (`docs/planning/19-keepsake-book.md`): A4, always the day
// look, a front page (KB2: the name and the oldest first's photo) and one page for each first,
// oldest first (KB1: the title, age and date on top, the photos sharing the page under them, then
// the note). A long note goes on to the next page. The drawings are the chosen theme's (KB3,
// `KeepsakeThemes.swift`). The photos go into the PDF as JPEGs made for print (about 250 dots an
// inch at their size on the page, with nothing else from the photo), so the file stays small and
// holds no place; the words and drawings stay sharp at any size.

/// One printed page, planned: what goes where, in A4 points.
struct KeepsakePagePlan: Hashable, Identifiable {
    enum Kind: Hashable {
        case cover
        /// The index of a first in `KeepsakeBook.firsts`.
        case first(Int)
    }

    struct Photo: Hashable {
        var id: String
        var box: KeepsakeLayout.Box
        var crop: MediaCrop
        var corner: Double
    }

    var id: Int
    var kind: Kind
    /// Shown at the foot; nil on the front page.
    var number: Int?
    var photos: [Photo] = []
    /// The part of the note on this page.
    var note = ""
    var noteTop = 0.0
    /// A page after the first one for the same first.
    var continued = false
    /// The big drawing, on a page or front page with no photo.
    var hero: CGRect?
}

enum KeepsakePaper {
    static let size = CGSize(width: KeepsakeLayout.pageWidth, height: KeepsakeLayout.pageHeight)
    static let titleTop = 84.0
    static let noteWidth = 470.0
    /// The front page's photo, or its big drawing, with room above it for the theme's top strip
    /// (the parents' ask, 30 Nov 2026: the clouds there had no space round them).
    static let coverBox = KeepsakeLayout.Box(x: KeepsakeLayout.margin, y: 104, width: KeepsakeLayout.contentWidth, height: 430)
    /// The name and words beside the front page's drawings.
    static let coverTextWidth = 290.0
    /// The big drawing on a first's page: drawn at this size only, standing on the foot of the
    /// page (each theme's drawing is laid out and checked at it). A note too long to leave room
    /// for it gives the page the theme's small foot drawings instead (review, 30 Nov 2026: a
    /// shorter box let parts of a drawing rise onto the note or the page number).
    static let heroHeight = 470.0
    /// The print size of a photo: dots per inch at its size on the page.
    static let printDPI = 250.0

    enum DrawError: Error { case couldNotDraw }

    /// The pages of `book`, measured: each first's title and note are measured at the page's width,
    /// so nothing is cut off (as the health visitor's paper does).
    /// `maxPages`: stop after that many (the screen's preview needs only the first two).
    @MainActor
    static func plan(_ book: KeepsakeBook, maxPages: Int = .max) -> [KeepsakePagePlan] {
        var pages = [KeepsakePagePlan(id: 0, kind: .cover, number: nil,
                                      photos: book.coverMedia.map { [.init(id: $0, box: coverBox, crop: book.coverCrop, corner: 16)] } ?? [],
                                      hero: book.coverMedia == nil ? CGRect(x: coverBox.x, y: coverBox.y, width: coverBox.width, height: coverBox.height) : nil)]
        var number = 0
        for (index, first) in book.firsts.enumerated() where pages.count < maxPages {
            var continued = false
            var rest = first.note
            repeat {
                number += 1
                var page = KeepsakePagePlan(id: pages.count, kind: .first(index), number: number, continued: continued)
                let headerBottom = titleTop + measure(KeepsakeHeader(title: first.title, line: continued ? "continued" : first.dateLine),
                                                       width: KeepsakeLayout.headerWidth)
                var noteTop = headerBottom + 14
                if !continued, !first.media.isEmpty {
                    let top = max(KeepsakeLayout.photosTop, headerBottom + 16)
                    let full = KeepsakeLayout.photoBoxes(count: first.media.count, top: top)
                    let fullHeight = (full.map(\.maxY).max() ?? top) - top
                    // A tall title leaves less room: the photos get shorter, never cut off.
                    let room = KeepsakeLayout.footTop - top - (rest.isEmpty ? 0 : 18 + 60)
                    let boxes = KeepsakeLayout.photoBoxes(count: first.media.count, top: top, heightScale: min(1, room / max(fullHeight, 1)))
                    page.photos = zip(first.media, boxes).map { id, box in
                        .init(id: id, box: box, crop: first.crops[id] ?? .middle, corner: 12)
                    }
                    noteTop = (boxes.map(\.maxY).max() ?? top) + 18
                }
                let room = KeepsakeLayout.footTop - noteTop
                let (shown, left) = split(rest, room: room)
                page.note = shown
                page.noteTop = noteTop
                rest = left
                if !continued, first.media.isEmpty, rest.isEmpty {
                    let noteBottom = noteTop + (shown.isEmpty ? 0 : measure(KeepsakeNote(text: shown), width: noteWidth))
                    let foot = KeepsakeArt.panel.maxY
                    if noteBottom + 24 <= foot - heroHeight {
                        page.hero = CGRect(x: KeepsakeLayout.margin, y: foot - heroHeight, width: KeepsakeLayout.contentWidth, height: heroHeight)
                    }
                }
                pages.append(page)
                continued = true
            } while !rest.isEmpty && pages.count < maxPages
        }
        return pages
    }

    /// The most of `text` that fits in `room` points at the note's width, ending after a space or
    /// a new line, and the rest. A single word too tall for the room (a long link) is cut by its
    /// characters. Always at least one character, so the pages always move on.
    @MainActor
    static func split(_ text: String, room: Double) -> (String, String) {
        guard !text.isEmpty else { return ("", "") }
        func fits(_ part: String) -> Bool { measure(KeepsakeNote(text: part), width: noteWidth) <= room }
        if fits(text) { return (text, "") }
        // Words with the spaces or new lines after them, so joining them gives the text back.
        var words: [String] = []
        var word = ""
        for character in text {
            if character.isWhitespace {
                word.append(character)
            } else {
                if let last = word.last, last.isWhitespace {
                    words.append(word)
                    word = ""
                }
                word.append(character)
            }
        }
        if !word.isEmpty { words.append(word) }
        var count = largest(upTo: words.count) { fits(words.prefix($0).joined()) }
        var shown = words.prefix(count).joined()
        if count == 0 {
            // One word taller than the room: as many of its characters as fit.
            let characters = Array(words[0])
            count = largest(upTo: characters.count) { fits(String(characters.prefix($0))) }
            shown = String(characters.prefix(max(count, 1)))
            let rest = String(characters.dropFirst(max(count, 1))) + words.dropFirst().joined()
            return (shown, rest.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let rest = words.dropFirst(count).joined()
        return (shown.trimmingCharacters(in: .whitespacesAndNewlines), rest.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// The largest count from 0 to `limit` that `fits`, when fitting only gets harder as the count
    /// grows.
    private static func largest(upTo limit: Int, fits: (Int) -> Bool) -> Int {
        var low = 0, high = limit
        while low < high {
            let middle = (low + high + 1) / 2
            if fits(middle) { low = middle } else { high = middle - 1 }
        }
        return low
    }

    /// A view's height at `width`, measured without drawing it (review, 30 Nov 2026).
    @MainActor
    static func measure<Content: View>(_ view: Content, width: Double) -> Double {
        let renderer = ImageRenderer(content: view.frame(width: width, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            .environment(\.colorScheme, .light).environment(\.dynamicTypeSize, .large))
        renderer.proposedSize = ProposedViewSize(width: width, height: nil)
        var height = 0.0
        renderer.render { size, _ in height = Double(size.height) }
        return height
    }

    /// The book as a PDF at `url`. The photos are made one page at a time, off the main thread;
    /// `progress` gets the pages done and the pages in all. Throws if it is cancelled, or if
    /// nothing could be drawn; a photo that can't be read leaves its soft tile showing.
    @MainActor
    static func write(_ book: KeepsakeBook, theme: KeepsakeTheme, files: MediaFiles, isVideo: @MainActor (String) -> Bool,
                      to url: URL, progress: @MainActor (Int, Int) -> Void) async throws {
        let pages = plan(book)
        var box = CGRect(origin: .zero, size: size)
        guard let consumer = CGDataConsumer(url: url as CFURL),
              let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { throw DrawError.couldNotDraw }
        defer { context.closePDF() }
        for (index, page) in pages.enumerated() {
            try Task.checkCancellation()
            var prints: [(KeepsakePagePlan.Photo, CGImage)] = []
            for photo in page.photos {
                let file = files.fileURL(photo.id), video = isVideo(photo.id)
                let data = await Task.detached(priority: .userInitiated) {
                    await printable(file: file, isVideo: video, box: photo.box, crop: photo.crop)
                }.value
                if let data, let provider = CGDataProvider(data: data as CFData),
                   let image = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) {
                    prints.append((photo, image))
                }
            }
            try Task.checkCancellation()
            let renderer = ImageRenderer(content: KeepsakePageView(book: book, page: page, theme: theme))
            renderer.proposedSize = ProposedViewSize(size)
            renderer.render { _, draw in
                context.beginPDFPage(nil)
                draw(context)
                // The photos on top, as JPEGs, in PDF points (whose 0, 0 is the bottom left).
                for (photo, image) in prints {
                    let rect = CGRect(x: photo.box.x, y: size.height - photo.box.y - photo.box.height,
                                      width: photo.box.width, height: photo.box.height)
                    context.saveGState()
                    context.addPath(CGPath(roundedRect: rect, cornerWidth: photo.corner, cornerHeight: photo.corner, transform: nil))
                    context.clip()
                    context.draw(image, in: rect)
                    context.restoreGState()
                }
                context.endPDFPage()
            }
            progress(index + 1, pages.count)
            await Task.yield()
        }
    }

    /// The part of a photo (or a video's first frame) that shows in `box`, as a JPEG at print
    /// size: a new picture, so nothing from the original file (no place, no camera) comes with it.
    nonisolated static func printable(file: URL, isVideo: Bool, box: KeepsakeLayout.Box, crop: MediaCrop) async -> Data? {
        let whole: CGImage?
        if isVideo {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: file, options: [AVURLAssetOverrideMIMETypeKey: "video/mp4"]))
            generator.appliesPreferredTrackTransform = true
            whole = try? await generator.image(at: .zero).image
        } else {
            whole = CGImageSourceCreateWithURL(file as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
        }
        guard let whole, box.width > 0, box.height > 0 else { return nil }
        let part = KeepsakeLayout.visiblePart(width: Double(whole.width), height: Double(whole.height),
                                             aspect: box.width / box.height, crop: crop)
        guard let cut = whole.cropping(to: CGRect(x: part.x, y: part.y, width: part.width, height: part.height).integral) else { return nil }
        // No bigger than the print needs, and never bigger than the photo is.
        let scale = min(1, box.width * printDPI / 72 / Double(cut.width))
        let width = max(1, Int((Double(cut.width) * scale).rounded())), height = max(1, Int((Double(cut.height) * scale).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                     bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        canvas.interpolationQuality = .high
        canvas.draw(cut, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let small = canvas.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, small, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}

/// A first's title, and its age and date (or "continued"), at the top of its page.
struct KeepsakeHeader: View {
    let title: String
    let line: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.custom("Fredoka-SemiBold", fixedSize: 32))
                .lineSpacing(-2)
                .fixedSize(horizontal: false, vertical: true)
            Text(line)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(KeepsakeInk.muted)
                .monospacedDigit()
        }
        .foregroundStyle(KeepsakeInk.text)
    }
}

/// A first's note on paper.
struct KeepsakeNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12.5, weight: .regular, design: .rounded))
            .lineSpacing(5)
            .foregroundStyle(KeepsakeInk.text)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The paper's words: the app's own day browns, on every theme (KB3).
enum KeepsakeInk {
    static let text = Color(uiColor: UIColor(rgb: 0x3A2A1E))
    static let muted = Color(uiColor: UIColor(rgb: 0x745F4E))
}

/// One A4 page, in fixed sizes so it lays out the same on every phone. With `images`, its photos
/// are drawn here (the screen's preview); without, each photo's place holds a soft tile and the
/// PDF draws the photo on top.
struct KeepsakePageView: View {
    let book: KeepsakeBook
    let page: KeepsakePagePlan
    let theme: KeepsakeTheme
    var images: [String: UIImage]?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.white
            PanelShape().fill(Color(uiColor: UIColor(rgb: theme.paper)))
            KeepsakeDrawing(marks: marks)
            ForEach(page.photos, id: \.self) { photo in
                place(photoView(photo), photo.box)
            }
            switch page.kind {
            case .cover: cover
            case .first(let index): first(book.firsts[index])
            }
            if let number = page.number {
                Text("\(number)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(KeepsakeInk.muted)
                    .frame(width: KeepsakePaper.size.width)
                    .offset(y: 768)
            }
        }
        .frame(width: KeepsakePaper.size.width, height: KeepsakePaper.size.height, alignment: .topLeading)
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
        // On screen the app sets `.fontDesign(.rounded)` for all text, which swaps Fredoka for SF
        // Pro Rounded (as `feedText` notes); the paper's other words name their own design.
        .fontDesign(nil)
    }

    private var marks: [KeepsakeMark] {
        switch page.kind {
        case .cover:
            return theme.cover + (page.hero.map { theme.hero($0) } ?? [])
        case .first:
            // A page with the big drawing has no foot drawings: the big one grows from the foot.
            return KeepsakeArt.sparkle + theme.pageTop + (page.hero.map { theme.hero($0) } ?? theme.pageFoot)
        }
    }

    private var cover: some View {
        let top = KeepsakePaper.coverBox.maxY + 28
        return VStack(alignment: .leading, spacing: 8) {
            if !book.name.isEmpty {
                Text(book.name)
                    .font(.custom("Fredoka-SemiBold", fixedSize: 64))
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
            }
            Text("Firsts")
                .font(.custom(book.name.isEmpty ? "Fredoka-SemiBold" : "Fredoka-Medium", fixedSize: book.name.isEmpty ? 64 : 30))
                .foregroundStyle(book.name.isEmpty ? KeepsakeInk.text : KeepsakeInk.muted)
            Text(book.bornLine)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(KeepsakeInk.muted)
                .padding(.top, 6)
        }
        .foregroundStyle(KeepsakeInk.text)
        .frame(width: KeepsakePaper.coverTextWidth, alignment: .leading)
        .offset(x: KeepsakeLayout.margin, y: top)
    }

    private func first(_ first: KeepsakeBook.First) -> some View {
        ZStack(alignment: .topLeading) {
            KeepsakeHeader(title: first.title, line: page.continued ? "continued" : first.dateLine)
                .frame(width: KeepsakeLayout.headerWidth, alignment: .leading)
                .offset(x: KeepsakeLayout.margin, y: KeepsakePaper.titleTop)
            if !page.note.isEmpty {
                KeepsakeNote(text: page.note)
                    .frame(width: KeepsakePaper.noteWidth, alignment: .leading)
                    .offset(x: KeepsakeLayout.margin, y: page.noteTop)
            }
        }
    }

    @ViewBuilder
    private func photoView(_ photo: KeepsakePagePlan.Photo) -> some View {
        let shape = RoundedRectangle(cornerRadius: photo.corner, style: .continuous)
        if let image = images?[photo.id] {
            KeepsakeCrop(image: image, box: photo.box, crop: photo.crop).clipShape(shape)
        } else {
            // The soft tile under the PDF's photo; it shows only if the photo can't be read.
            shape.fill(Color.white.opacity(0.7))
        }
    }

    private func place(_ view: some View, _ box: KeepsakeLayout.Box) -> some View {
        view.frame(width: box.width, height: box.height).offset(x: box.x, y: box.y)
    }
}

/// A photo cut to its box around its crop, for the screen's preview (the PDF cuts the file itself).
struct KeepsakeCrop: View {
    let image: UIImage
    let box: KeepsakeLayout.Box
    let crop: MediaCrop

    var body: some View {
        let part = KeepsakeLayout.visiblePart(width: Double(image.size.width), height: Double(image.size.height),
                                             aspect: box.width / box.height, crop: crop)
        let scale = part.width > 0 ? box.width / part.width : 1
        Image(uiImage: image)
            .resizable()
            .frame(width: image.size.width * scale, height: image.size.height * scale)
            .offset(x: -part.x * scale, y: -part.y * scale)
            .frame(width: box.width, height: box.height, alignment: .topLeading)
    }
}
