import Foundation
import Testing
@testable import FeedingCore

/// The keepsake book (`docs/planning/19-keepsake-book.md`): what it holds and where the photos go.
@Suite("Firsts: the keepsake book")
struct KeepsakeBookTests {
    let t0 = at(2026, 11, 18, 10, 0)

    func household(name: String = "Robin", birth: String? = "2026-09-17") throws -> HouseholdData {
        var data = HouseholdData()
        data.put(PlainRecord(type: .baby, name: baby, modifiedAt: t0,
                             payload: try PayloadCoder.encode(BabyPayload(name: name, birthDate: birth.map(date)))))
        data.addMilestone(id: "smile", babyID: baby, title: "First smile", note: "  At the morning feed.\n", media: ["m1", "m2"],
                          crops: ["m2": MediaCrop(x: 0.2, y: 0.5)], at: at(2026, 10, 31, 7, 0), by: parentA,
                          timeZoneID: "Europe/London", now: t0)
        data.addMilestone(id: "cuddle", babyID: baby, title: "First cuddle", at: at(2026, 9, 17, 15, 0), by: parentB,
                          timeZoneID: "Europe/London", now: t0)
        data.addMilestone(id: "bath", babyID: baby, title: "First bath", media: ["m3"], crops: ["m3": MediaCrop(x: 0.5, y: 0.1)],
                          at: at(2026, 10, 1, 18, 0), by: parentB, timeZoneID: "Europe/London", now: t0)
        let gone = data.addMilestone(babyID: baby, title: "Deleted", media: ["m5"], at: at(2026, 11, 2, 9, 0), by: parentB,
                                     timeZoneID: "Europe/London", now: t0)
        data.delete(gone ?? "", by: parentB, now: t0)
        return data
    }

    @Test func everyFirstIsInOldestFirstWithItsAgeDateAndNote() throws {
        let book = try household().keepsakeBook(babyID: baby)
        #expect(book.firsts.map(\.title) == ["First cuddle", "First bath", "First smile"])
        #expect(book.firsts.map(\.dateLine) == ["Day of birth · 17 Sep 2026", "2 weeks · 1 Oct 2026", "6 weeks · 31 Oct 2026"])
        #expect(book.firsts[2].note == "At the morning feed.")
        #expect(book.firsts[2].media == ["m1", "m2"])
        #expect(book.firsts[2].crops == ["m2": MediaCrop(x: 0.2, y: 0.5)])
        #expect(book.mediaIDs == ["m3", "m1", "m2"])
        #expect(!book.firsts.contains { $0.title == "Deleted" })
    }

    /// KB2: the front page has the name, the birth date and the count, and the cover of the oldest
    /// first that has a photo.
    @Test func theFrontPageHasTheNameAndTheOldestPhoto() throws {
        let book = try household().keepsakeBook(babyID: baby)
        #expect(book.name == "Robin")
        #expect(book.bornLine == "Born 17 Sep 2026 · 3 firsts")
        #expect(book.coverMedia == "m3")
        #expect(book.coverCrop == MediaCrop(x: 0.5, y: 0.1))
        #expect(book.fileTitle == "Robin's firsts")
    }

    @Test func withNoNameOrBirthDateTheFrontPageSaysLess() throws {
        let book = try household(name: "  ", birth: nil).keepsakeBook(babyID: baby)
        #expect(book.name.isEmpty)
        #expect(book.bornLine == "3 firsts")
        #expect(book.fileTitle == "Firsts")
        #expect(book.firsts[0].dateLine == "17 Sep 2026")
    }

    /// "Save without these": a photo left out leaves its page and the front page.
    @Test func leftOutPhotosLeaveTheirPagesAndTheFrontPage() throws {
        let book = try household().keepsakeBook(babyID: baby, leavingOut: ["m3", "m2"])
        #expect(book.firsts[1].media.isEmpty)
        #expect(book.firsts[2].media == ["m1"])
        #expect(book.firsts[2].crops.isEmpty)
        #expect(book.coverMedia == "m1")
        #expect(book.coverCrop == .middle)
    }

    @Test func aBookWithNoPhotosHasNoFrontPagePhoto() throws {
        let book = try household().keepsakeBook(babyID: baby, leavingOut: ["m1", "m2", "m3"])
        #expect(book.coverMedia == nil)
        #expect(book.mediaIDs.isEmpty)
    }

    @Test func oneFirstIsCountedAsOne() throws {
        var data = HouseholdData()
        data.addMilestone(id: "only", babyID: baby, title: "First smile", at: at(2026, 10, 31, 7, 0), by: parentA,
                          timeZoneID: "Europe/London", now: t0)
        #expect(data.keepsakeBook(babyID: baby).bornLine == "1 first")
    }

    // MARK: Where the photos go

    @Test func thePhotosShareTheColumnWithNoOverlap() {
        for count in 1...4 {
            let boxes = KeepsakeLayout.photoBoxes(count: count, top: KeepsakeLayout.photosTop)
            #expect(boxes.count == count)
            for box in boxes {
                #expect(box.x >= KeepsakeLayout.margin - 0.001)
                #expect(box.x + box.width <= KeepsakeLayout.pageWidth - KeepsakeLayout.margin + 0.001)
                #expect(box.maxY < KeepsakeLayout.footTop)
            }
            for (i, a) in boxes.enumerated() {
                for b in boxes[(i + 1)...] {
                    let apart = a.x + a.width <= b.x || b.x + b.width <= a.x || a.maxY <= b.y || b.maxY <= a.y
                    #expect(apart, "\(count) photos: boxes overlap")
                }
            }
        }
        #expect(KeepsakeLayout.photoBoxes(count: 0, top: 0).isEmpty)
        #expect(KeepsakeLayout.photoBoxes(count: 9, top: 0).count == 4)
    }

    @Test func aShorterBlockKeepsItsWidths() {
        let full = KeepsakeLayout.photoBoxes(count: 3, top: 200)
        let short = KeepsakeLayout.photoBoxes(count: 3, top: 200, heightScale: 0.5)
        #expect(short.map(\.width) == full.map(\.width))
        #expect(short[0].height == full[0].height / 2)
        #expect(KeepsakeLayout.photoBoxes(count: 1, top: 0, heightScale: 0.01)[0].height == 368 * 0.3)
    }

    @Test func aWidePhotoShowsAllItsHeightAroundTheCrop() {
        // 4000 × 2000 in a square box, crop on the left: the left square.
        let left = KeepsakeLayout.visiblePart(width: 4000, height: 2000, aspect: 1, crop: MediaCrop(x: 0, y: 0.5))
        #expect(left == .init(x: 0, y: 0, width: 2000, height: 2000))
        let middle = KeepsakeLayout.visiblePart(width: 4000, height: 2000, aspect: 1, crop: .middle)
        #expect(middle == .init(x: 1000, y: 0, width: 2000, height: 2000))
        let right = KeepsakeLayout.visiblePart(width: 4000, height: 2000, aspect: 1, crop: MediaCrop(x: 0.9, y: 0.5))
        #expect(right == .init(x: 2000, y: 0, width: 2000, height: 2000))
    }

    @Test func aTallPhotoShowsAllItsWidthAroundTheCrop() {
        // 1000 × 2000 in a 2:1 box, crop near the top: the band at the very top.
        let top = KeepsakeLayout.visiblePart(width: 1000, height: 2000, aspect: 2, crop: MediaCrop(x: 0.5, y: 0.05))
        #expect(top == .init(x: 0, y: 0, width: 1000, height: 500))
        let lower = KeepsakeLayout.visiblePart(width: 1000, height: 2000, aspect: 2, crop: MediaCrop(x: 0.5, y: 0.5))
        #expect(lower == .init(x: 0, y: 750, width: 1000, height: 500))
    }

    @Test func aPhotoOfTheBoxsShapeShowsWhole() {
        #expect(KeepsakeLayout.visiblePart(width: 1600, height: 1200, aspect: 4.0 / 3.0, crop: MediaCrop(x: 0, y: 1))
                == .init(x: 0, y: 0, width: 1600, height: 1200))
        #expect(KeepsakeLayout.visiblePart(width: 0, height: 100, aspect: 1, crop: .middle).width == 0)
    }
}
