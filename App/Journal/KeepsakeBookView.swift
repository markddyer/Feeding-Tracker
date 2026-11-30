import FeedingCore
import SwiftUI

/// "Make a keepsake book" (`docs/planning/19-keepsake-book.md`), from the Journal's "…" menu: the
/// chosen theme's front page and first page, the five themes, then "Make the book" and the same
/// steps as the export (getting photos, making the book, "Save the file"). Nothing leaves the phone
/// until a parent saves or shares the file.
struct KeepsakeBookView: View {
    let babyID: String
    @State private var choice: KeepsakeChoice
    @State private var exporter: JournalExporter
    @State private var preview: Preview?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.look) private var look

    private let model = AppModel.shared

    /// What the preview is drawn from.
    struct PreviewInputs: Equatable {
        var book: KeepsakeBook
        var theme: KeepsakeTheme
        var photos: Int
    }

    /// The front page and the first page, drawn as pictures in the chosen theme.
    struct Preview {
        var pages: [(cover: Bool, picture: UIImage)]
    }

    init(babyID: String) {
        self.babyID = babyID
        let choice = KeepsakeChoice()
        _choice = State(initialValue: choice)
        _exporter = State(initialValue: JournalExporter.liveBook(babyID: babyID) { choice.theme })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Keepsake book").feedText(.title).accessibilityAddTraits(.isHeader)
                    if model.store.data.milestones(babyID: babyID).isEmpty {
                        Text("Add a first to make a book. Each first gets its own page.")
                            .feedText(.body)
                            .foregroundStyle(Theme.textMuted)
                    } else {
                        pages
                        themes
                        ExporterControls(exporter: exporter, words: JournalText.book, start: "Make the book",
                                         saveWithout: JournalText.makeWithout)
                    }
                }
                .padding(16)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .foregroundStyle(Theme.text)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Keepsake book")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.tint(Theme.text) }
            }
        }
        .onDisappear { exporter.close() }
        // Drawn again when the theme, a first or a photo on this phone changes (review, 30 Nov 2026).
        .task(id: PreviewInputs(book: model.store.data.keepsakeBook(babyID: babyID), theme: choice.theme,
                                photos: model.media.fileVersions.values.reduce(0, +))) { makePreview() }
    }

    /// The front page and the first page, in the chosen theme, as the book will print them.
    @ViewBuilder
    private var pages: some View {
        if let preview {
            HStack(alignment: .top, spacing: 12) {
                ForEach(preview.pages.indices, id: \.self) { index in
                    let page = preview.pages[index]
                    Image(uiImage: page.picture)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(Theme.track, lineWidth: 1))
                        .modifier(NightDimmed(look: look))
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(page.cover ? "The front page, in \(choice.theme.name)" : "The first page, in \(choice.theme.name)")
                }
            }
        }
    }

    /// The five themes (KB3), each with its paper colour and what it shows.
    private var themes: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Theme").feedText(.dayHeading).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(KeepsakeTheme.allCases) { theme in
                    let chosen = theme == choice.theme
                    Button {
                        choose(theme)
                    } label: {
                        HStack(spacing: 12) {
                            Circle()
                                .fill(Color(uiColor: UIColor(rgb: theme.paper)))
                                .modifier(NightDimmed(look: look))
                                .overlay(Circle().stroke(Theme.textMuted.opacity(0.5), lineWidth: 1))
                                .frame(width: 28, height: 28)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(theme.name).feedText(.body).fontWeight(.semibold)
                                Text(theme.about).feedText(.subheadline).foregroundStyle(Theme.textMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 8)
                            if chosen {
                                Image(systemName: "checkmark").fontWeight(.semibold).accessibilityHidden(true)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(minHeight: 56)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                    if theme != KeepsakeTheme.allCases.last {
                        Rectangle().fill(Theme.background).frame(height: 1).padding(.leading, 54)
                    }
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .disabled(exporter.isWorking)
        }
    }

    /// A new theme: a book already made in the old one goes, so the file always matches.
    private func choose(_ theme: KeepsakeTheme) {
        guard theme != choice.theme else { return }
        choice.theme = theme
        if case .done = exporter.state { exporter.cancel() }
    }

    /// Draws the front page and the first page as the book will print them, with the photos'
    /// small copies, in the chosen theme. Drawn again when the theme or the firsts change.
    private func makePreview() {
        let book = model.store.data.keepsakeBook(babyID: babyID)
        guard !book.firsts.isEmpty else {
            preview = nil
            return
        }
        let plans = KeepsakePaper.plan(book, maxPages: 2)
        let files = MediaFiles.appGroup()
        var images: [String: UIImage] = [:]
        for id in Set(plans.flatMap { $0.photos.map(\.id) }) {
            guard let files else { break }
            let url = files.hasThumbnail(id) ? files.thumbnailURL(id) : files.fileURL(id)
            if !model.isVideo(id) || files.hasThumbnail(id), let image = UIImage(contentsOfFile: url.path) { images[id] = image }
        }
        let theme = choice.theme
        preview = Preview(pages: plans.compactMap { plan in
            let renderer = ImageRenderer(content: KeepsakePageView(book: book, page: plan, theme: theme, images: images))
            renderer.proposedSize = ProposedViewSize(KeepsakePaper.size)
            renderer.scale = 1.5
            return renderer.uiImage.map { (cover: plan.kind == .cover, picture: $0) }
        })
    }
}

/// The chosen theme, kept on this phone (a per-phone convenience: the book itself is made fresh
/// each time).
@MainActor
@Observable
final class KeepsakeChoice {
    static let key = "journal.bookTheme"

    var theme: KeepsakeTheme {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: Self.key) }
    }

    init() {
        theme = KeepsakeTheme(rawValue: UserDefaults.standard.string(forKey: Self.key) ?? "") ?? .plain
    }
}

/// An A4 page shrunk to the width it is given, with a thin edge.
struct PaperThumbnail<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Color.clear
            .aspectRatio(KeepsakePaper.size.width / KeepsakePaper.size.height, contentMode: .fit)
            .overlay(alignment: .topLeading) {
                GeometryReader { proxy in
                    content.scaleEffect(proxy.size.width / KeepsakePaper.size.width, anchor: .topLeading)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(Theme.track, lineWidth: 1))
            .frame(maxWidth: .infinity)
    }
}
