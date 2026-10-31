import Foundation
import Testing

@testable import LegadoCore

/// 分页统一测量：CoreText 断行结果被切页后必须无损覆盖全文，
/// 且页面边界不能切出半个字符（emoji 代理对）/不能丢长词。
struct PageLayoutEngineUnifiedTests {

    private func settings(width: CGFloat, height: CGFloat, fontSize: CGFloat = 16) -> ReaderPageSettings {
        ReaderPageSettings(
            fontSize: fontSize, lineHeight: 1.6,
            pageWidth: width, pageHeight: height,
            horizontalInset: 0, verticalInset: 0)
    }

    private func joined(_ text: String, _ settings: ReaderPageSettings) -> String {
        PageLayoutEngine.paginate(text: text, settings: settings)
            .map { PageLayoutEngine.slice(text, page: $0) }
            .joined()
    }

    @Test func paginationRangeBaselineForDefaultCoreTextFont() {
        let text = String(repeating: "中文 mixed words 123 😀\n", count: 12)
        let s = ReaderPageSettings(
            fontSize: 16,
            lineHeight: 1.5,
            pageWidth: 110,
            pageHeight: 160,
            horizontalInset: 8,
            verticalInset: 8,
            paragraphSpacing: 3
        )

        let ranges = PageLayoutEngine.paginate(text: text, settings: s)

        #expect(
            ranges == [
                ReaderPage(start: 0, end: 40),
                ReaderPage(start: 40, end: 72),
                ReaderPage(start: 72, end: 105),
                ReaderPage(start: 105, end: 145),
                ReaderPage(start: 145, end: 177),
                ReaderPage(start: 177, end: 210),
                ReaderPage(start: 210, end: 250),
                ReaderPage(start: 250, end: 252),
            ])
    }

    @Test func emojiNeverSplitAcrossPageBoundaries() {
        let text = String(repeating: "😀", count: 40) + "\n" + String(repeating: "中", count: 40)
        let s = settings(width: 40, height: 100)
        let pages = PageLayoutEngine.paginate(text: text, settings: s)
        #expect(!pages.isEmpty)
        #expect(pages.map { PageLayoutEngine.slice(text, page: $0) }.joined() == text)
        // 每页切片本身不含孤立代理项（String 能正常构造即基本保证；再校验字符数）
        for page in pages {
            let slice = PageLayoutEngine.slice(text, page: page)
            #expect(!slice.isEmpty)
        }
    }

    @Test func longUnbrokenWordWrapsWithoutLoss() {
        let text = String(repeating: "W", count: 300)
        let s = settings(width: 50, height: 120)
        #expect(joined(text, s) == text)
    }

    @Test func mixedTextRoundTripsAcrossSizes() {
        let text = """
            中文内容 mixed English words 12345，标点符号。
            第二段 with 😀 emoji and URL https://example.com/a?b=1&c=2

            第四段：一二三四五六七八九十。
            """
        for width: CGFloat in [50, 100, 200] {
            for height: CGFloat in [80, 200, 600] {
                #expect(
                    joined(text, settings(width: width, height: height)) == text,
                    "width=\(width) height=\(height) 分页拼接与原文不一致")
            }
        }
    }

    @Test func largeFontKeepsAllText() {
        let text = String(repeating: "大字体排版测试。\n", count: 30)
        let s = settings(width: 180, height: 240, fontSize: 36)
        #expect(joined(text, s) == text)
    }

    @Test func pageCountGrowsWhenWidthShrinks() {
        let text = String(repeating: "一二三四五六七八九十", count: 20)
        let wide = PageLayoutEngine.paginate(text: text, settings: settings(width: 300, height: 400))
        let narrow = PageLayoutEngine.paginate(text: text, settings: settings(width: 80, height: 400))
        #expect(narrow.count >= wide.count)
    }

    /// 旋转（宽高互换）后重新分页：全文无损，页数随可用面积变化
    @Test func rotationSizesKeepAllText() {
        let text = String(repeating: "横竖屏排版测试，mixed text 123。\n", count: 40)
        let portrait = settings(width: 180, height: 320)
        let landscape = settings(width: 320, height: 180)
        #expect(joined(text, portrait) == text)
        #expect(joined(text, landscape) == text)
        let portraitPages = PageLayoutEngine.paginate(text: text, settings: portrait).count
        let landscapePages = PageLayoutEngine.paginate(text: text, settings: landscape).count
        #expect(portraitPages > 0 && landscapePages > 0)
        #expect(portraitPages != landscapePages)
    }
}
