import LegadoCore
import SwiftUI

/// 朗读高亮与进度百分比（从 ReaderView 主文件抽出，控制文件行数）。
/// 依赖的 `utf16Prefix` / `scrollParagraphs` 由主文件维护，这里只做只读换算。
extension ReaderView {
    /// 当前朗读句在本页文本（`slice(displayContent, page:)`）内的 UTF-16 范围。
    func highlightLocalRange(for page: ReaderPage) -> NSRange? {
        guard let hr = tts.highlightRange,
            utf16Prefix.indices.contains(page.start),
            utf16Prefix.indices.contains(page.end)
        else { return nil }
        let pageStart = utf16Prefix[page.start]
        let pageEnd = utf16Prefix[page.end]
        let localStart = hr.location - pageStart
        let localEnd = hr.location + hr.length - pageStart
        let clampedStart = max(localStart, 0)
        let clampedEnd = min(localEnd, pageEnd - pageStart)
        guard clampedEnd > clampedStart else { return nil }
        return NSRange(location: clampedStart, length: clampedEnd - clampedStart)
    }

    /// 自动翻页：把当前页定位到包含朗读句的页（TTS 播放中；可在阅读设置关闭联动）。
    func turnToHighlightPage() {
        guard ttsFollow else { return }
        guard let hr = tts.highlightRange, !pages.isEmpty, tts.isActive else { return }
        for (i, page) in pages.enumerated() {
            guard utf16Prefix.indices.contains(page.start), utf16Prefix.indices.contains(page.end) else { continue }
            let ps = utf16Prefix[page.start]
            let pe = utf16Prefix[page.end]
            if hr.location >= ps && hr.location + hr.length <= pe {
                if currentPage != i { currentPage = i }
                return
            }
        }
        // 跨页句：定位到包含其起始字符的页
        if let startPage = pages.firstIndex(where: { page in
            guard utf16Prefix.indices.contains(page.start), utf16Prefix.indices.contains(page.end) else { return false }
            return hr.location >= utf16Prefix[page.start] && hr.location < utf16Prefix[page.end]
        }) {
            if currentPage != startPage { currentPage = startPage }
        }
    }

    /// 全书进度百分比（左下角常驻，番茄式）
    var globalProgressPercent: Int {
        let value = ReaderProgress.sliderValue(
            page: globalPageOffset + currentPage,
            pageCount: max(totalBookPages, 1)
        )
        return Int((value * 100).rounded())
    }
}
