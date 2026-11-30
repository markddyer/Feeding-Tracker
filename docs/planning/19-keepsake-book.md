# The keepsake book (30 Nov 2026)

A printable book of the baby's firsts: one A4 page for each first, oldest first, with a front
page, in a theme the parents choose each time they make it. Made on the phone as a PDF; printed at
home or at any print shop. No print service in the app. This was X5 of the journal's CEO review
(`07-milestones-journal.md`, D12 B: "put it off until there are enough firsts to fill a book",
in `TODOS.md` since 17 Nov 2026). Parent A asked for it on 30 Nov 2026 (B over my pick of the
one-tap "Moment" button, X3, which stays in `TODOS.md`).

## Decisions

| # | Question | Answer | Notes |
|---|---|---|---|
| KB1 | How a page looks | **B, words on top, photos in a grid** (Parent A, against my pick A, "big photo, small ones under") | The title (Fredoka 32), then the age and date, then the photos sharing the column: 1 is one wide photo, 2 side by side, 3 one wide over two, 4 two by two; then the note. Each photo is cut to its box around its crop (D39's square crop centre, as the point kept in view). |
| KB2 | The front page | **B, the name with a photo** (my pick) | The name (Fredoka 64, shrinks to fit), "Firsts", then "Born 7 Sep 2026 · 12 firsts", under the cover photo of the oldest first that has one. With no name: "Firsts" alone, big. With no photo at all: the theme's big drawing in the photo's place. |
| KB3 | Themes | **Plain, Starry night, Clouds and balloons, Garden, By the sea**, chosen each time the book is made (Parent A: "options for themes for the background and … graphical elements that are relevant to children") | Drawn by the app as paths (`App/Journal/KeepsakeThemes.swift`), so they stay sharp and the PDF stays small. The colour stops at a thin white edge (17 pt), as a home printer can't print to the edge. Amount of drawing: **A, as drawn** (my pick). Our own simple drawings, no characters. |
| KB4 | What the book holds | Settled with the round-one drawings, unchanged by the parents | Every first, oldest first, one page each, with its note; a long note goes on to the next page ("continued"). Who logged a first is not in the book. A video shows as its first frame. A4 (a print shop can print it at A5: the same shape). From the Journal's "…" menu, "Make a keepsake book", beside "Export the journal". Photos not on the phone yet are fetched first, as the export does. Nothing leaves the phone until a parent saves or shares the file. |

### The parents' asks on the drawings (30 Nov 2026)

Each was made in the drawings and in the app the same day:
- Every theme: more variety. A page with no photo has one big drawing that grows from the foot of
  the page, with no small foot drawings under it. The page number sits in the middle of the foot,
  clear of the drawings.
- Starry night: the moon tilted a little (anticlockwise, the second try); a cloud in front of it on
  one page only (the big drawing).
- Clouds and balloons: hot-air balloons only, never party balloons; each kite leans a little; no
  cloud cut off by the page's edge; the front page's top strip is taller (the photo starts at
  104 pt, not 84), so the clouds there have room above and below.
- Garden: whole plants growing from the foot (tulips, daisies, bluebells, round flowers, grass);
  only flower heads in the top corners; ladybirds at different angles, and by the ground always on
  a stem or a leaf; butterflies with big wings in proportion (two broad top wings bulging up and
  out, two smaller bottom wings bulging down and out), each in its own colours, never touching a
  flower.
- By the sea: the boat always sits in the waves; no fish above the waves; fish swim both ways.

The drawings the parents approved: `designs/keepsake-book-20261130/round2.html` in the gstack
design folder (round one, the page looks and front pages: `round1.html`).

## How it works

- **What goes in** (`FeedingCore/Sources/FeedingCore/Store/KeepsakeBook.swift`, Foundation only,
  tested on Linux): `HouseholdData.keepsakeBook(babyID:leavingOut:)` gives the name, the front
  page's line and photo, and each first's title, "6 weeks · 19 Oct 2026" (always with the year),
  note, items and crops, oldest first. `KeepsakeLayout` holds the page's places in points
  (595 × 842), `photoBoxes(count:top:heightScale:)` and `visiblePart(width:height:aspect:crop:)`.
- **The pages** (`App/Journal/KeepsakeBook.swift`): `KeepsakePaper.plan` measures each title and
  note at the page's width (as the health visitor's paper does), shortens the photos under a very
  long title rather than run into the foot, splits a long note after a space or a new line (a word
  too long for the room, such as a link, by its characters), and gives a page with no photo its big
  drawing only when the whole drawing fits under the note (470 pt, the size each theme's drawing
  is laid out and checked at); a longer note gets the theme's small foot drawings instead.
  Measuring sizes a view without drawing it. `KeepsakePageView` draws one page in
  SwiftUI, always the day look; it takes `.fontDesign(nil)`, as the app's own `.fontDesign(.rounded)`
  would swap Fredoka for SF Pro Rounded on screen.
- **The PDF** (`KeepsakePaper.write`): one page at a time into a `CGContext` PDF written straight
  to the file. The words and drawings are SwiftUI's vector drawing; each photo is cut to its box and
  made a new JPEG at about 250 dots an inch at its printed size (`printable`), then drawn with
  `CGImage(jpegDataProviderSource:)`, so the PDF holds it as a JPEG (`/DCTDecode`). A test book of
  four pages and five pictures is 125 to 181 KB. Nothing from the photo file comes with it: no
  place, no camera.
- **Making it** (`JournalExporter` in `JournalOutput.swift`, with `Sources.makeBook`): the export's
  own steps, unchanged: fetch what isn't on the phone behind the feeds, the space check with the
  reserve, a continued-processing task so it carries on when the phone is locked, missing items
  named with "Make it without these", and the file kept until the screen closes. The book has its
  own saved state (`journal.bookResume`) and notice (`journalBook`), so a notice about one never
  reopens the other.
- **The screen** (`App/Journal/KeepsakeBookView.swift`): the chosen theme's front page and first
  page as two pictures (drawn with the photos' small copies, dimmed at night), the five themes as
  rows with their paper colour, then "Make the book" and the export's steps (`ExporterControls`,
  shared with Export). A new theme after the book is made clears the old file, so the file always
  matches the theme shown. The theme is kept on this phone (`journal.bookTheme`).

## Rules it keeps

- Facts only: the book holds what the parents wrote. No typical ages, no "late" or "early".
- No new data: no schema change, no payload change, nothing synced. The AI parts are untouched
  (the core file is in `Store/`, not `Insights/`), so it needs no model tests.
- The repo stays free of personal data: the tests use made-up names and pictures.

## Tests

- `FeedingCore/Tests/FeedingCoreTests/KeepsakeBookTests.swift` (11): order, the age and date
  line, the front page with and without a name, birth date or photo, left-out items, one first,
  the photo boxes, and the part of a photo shown. (Who logged a first can't be in the book: the
  type has no place for it.)
- `AppTests/KeepsakeBookTests.swift` (11): a real book in every theme (pages, A4, the words as
  text, the pictures as JPEGs), a printed photo with no place at its print size, a video's first
  frame, a long note going on, a note with no spaces and one very long word going on with nothing
  lost, the two-page preview, the big drawing (and none under a longer note), a long title, every
  theme's drawings clear of the words, photos, page number and page edge (the big drawings in
  their boxes, on a first's page and a front page with no photo), the screen's words, and the
  book's own saved state. The test pictures are flat colours, so the size check says only that
  pictures go in as JPEGs, not how big a real book is.
  `TEST_RUNNER_KEEPSAKE_PDF_OUT=<folder>` keeps a copy of each test book to look at.
- `UITests/KeepsakeBookFlowTests` (the `FeedingDevAudit` scheme): from the Journal's menu, a theme
  chosen, a missing photo named, "Make it without this one", "Save the file", and a new theme
  clearing the old file. The audit's `testKeepsake` covers the screen by day, at night and at the
  largest text.
- Feeding Dev: `-openScreen keepsake` (with `-journal.bookTheme garden`, or `plain`, `stars`,
  `clouds`, `sea`) and `-openScreen keepsakePage -keepsakePage 1` (one page, 0 is the front page).

## Outside review (30 Nov 2026)

Codex had reached its usage limit (until 2 Dec 2026 14:41), so a Claude reviewer stood in (about
249,000 tokens): no high-severity faults and no change to the export's own behaviour. Fixed:
1. (Medium) On a page with no photo and a long note, the big drawing could rise onto the note or
   the page number (sizes followed the box's width as its height shrank): it now appears only at
   its full size, and the drawings test checks every big drawing inside its box and off the page
   number. The checks found the garden's tall flower and the sea's mast on a photo-less front page
   poking out; the tall flower is a little shorter, further left, with one leaf on its left (so it
   touches neither the daisy nor its leaves, with the ladybird on that leaf), and the boat's size
   follows the box's height too.
2. The screen's preview could show more than two pages for a first with a long note.
3. A note with no spaces (a list on separate lines, a long link) could run off the page: it now
   breaks after new lines, and inside a word too long for the page.
4. Measuring drew a full picture each time; it now measures without drawing.
5. With the phone locked, iOS saw no progress while the pages were made: the pages now count.
6. The space check counted every full-size photo and video for a book that holds print-size
   pictures: it now counts at most 1 MB an item for the book.
7. The preview now redraws when a photo arrives or a first changes, not only on a new theme.
8. With no photos to get, the screen goes straight to "Making the book" (never "0 of 0").
9. A test that couldn't fail (who logged a first) was taken out; the size test now says what it
   shows.

## Still to do

- Print a page on a real printer, at home and from a print shop's upload, to check the colours and
  the white edge.
- Make a book on the phones with real photos and videos, with the phone locked partway.
- The open Duo: the screen is one column up to 640 pt wide; check it there.
