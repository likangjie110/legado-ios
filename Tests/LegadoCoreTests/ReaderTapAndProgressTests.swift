import CoreGraphics
import Foundation
import Testing
@testable import LegadoCore

@Suite("ReaderTapZone")
struct ReaderTapZoneTests {

    @Test("三列：左中右")
    func columns3() {
        #expect(ReaderTapZone.action(x: 0.1, y: 0.5) == .prevPage)
        #expect(ReaderTapZone.action(x: 0.5, y: 0.5) == .toggleMenu)
        #expect(ReaderTapZone.action(x: 0.9, y: 0.5) == .nextPage)
    }

    @Test("九宫中心为菜单")
    func gridCenter() {
        #expect(ReaderTapZone.action(x: 0.5, y: 0.5, layout: .grid3x3) == .toggleMenu)
        #expect(ReaderTapZone.action(x: 0.1, y: 0.1, layout: .grid3x3) == .prevPage)
        #expect(ReaderTapZone.action(x: 0.9, y: 0.9, layout: .grid3x3) == .nextPage)
    }

    @Test("像素坐标映射")
    func pointInSize() {
        let a = ReaderTapZone.action(point: CGPoint(x: 10, y: 100), in: CGSize(width: 300, height: 600))
        #expect(a == .prevPage)
        let b = ReaderTapZone.action(point: CGPoint(x: 250, y: 100), in: CGSize(width: 300, height: 600))
        #expect(b == .nextPage)
    }
}

@Suite("ReaderProgress")
struct ReaderProgressTests {

    @Test("页滑块边界")
    func pageBounds() {
        #expect(ReaderProgress.pageIndex(slider: 0, pageCount: 10) == 0)
        #expect(ReaderProgress.pageIndex(slider: 1, pageCount: 10) == 9)
        #expect(ReaderProgress.pageIndex(slider: 0.5, pageCount: 5) == 2)
        #expect(ReaderProgress.pageIndex(slider: 0.5, pageCount: 1) == 0)
        #expect(ReaderProgress.pageIndex(slider: 0.5, pageCount: 0) == 0)
    }

    @Test("往返一致")
    func roundTrip() {
        for p in 0..<7 {
            let s = ReaderProgress.sliderValue(page: p, pageCount: 7)
            #expect(ReaderProgress.pageIndex(slider: s, pageCount: 7) == p)
        }
    }

    @Test("章进度")
    func chapter() {
        #expect(ReaderProgress.chapterIndex(slider: 0, chapterCount: 100) == 0)
        #expect(ReaderProgress.chapterIndex(slider: 1, chapterCount: 100) == 99)
        let s = ReaderProgress.sliderValue(chapter: 49, chapterCount: 100)
        #expect(ReaderProgress.chapterIndex(slider: s, chapterCount: 100) == 49)
    }
}
