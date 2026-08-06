import Foundation
#if os(macOS)
import AppKit
typealias ReaderPlatformFont = NSFont
#else
import UIKit
typealias ReaderPlatformFont = UIFont
#endif

/// 阅读页排版设置
public struct ReaderPageSettings: Equatable {
    public var fontSize: CGFloat
    /// 行高倍数（行高 = fontSize * lineHeight）
    public var lineHeight: CGFloat
    public var pageWidth: CGFloat
    public var pageHeight: CGFloat
    public var horizontalInset: CGFloat
    public var verticalInset: CGFloat

    public init(
        fontSize: CGFloat = 18,
        lineHeight: CGFloat = 1.6,
        pageWidth: CGFloat = 375,
        pageHeight: CGFloat = 700,
        horizontalInset: CGFloat = 20,
        verticalInset: CGFloat = 24
    ) {
        self.fontSize = fontSize
        self.lineHeight = lineHeight
        self.pageWidth = pageWidth
        self.pageHeight = pageHeight
        self.horizontalInset = horizontalInset
        self.verticalInset = verticalInset
    }

    /// 每页可容纳行数
    var linesPerPage: Int {
        let lineH = fontSize * lineHeight
        let available = max(pageHeight - verticalInset * 2, lineH)
        return max(Int(floor(available / lineH)), 1)
    }
}

/// 阅读页范围（字符偏移，end 为开区间）
public struct ReaderPage: Equatable {
    public var start: Int
    public var end: Int

    public init(start: Int, end: Int) {
        self.start = start
        self.end = end
    }
}

/// 文本分页引擎：按字符宽度贪心换行 → 按行数打包成页。
public enum PageLayoutEngine {

    /// 分页
    public static func paginate(text: String, settings: ReaderPageSettings) -> [ReaderPage] {
        guard !text.isEmpty else { return [] }
        let font = ReaderPlatformFont.systemFont(ofSize: settings.fontSize)
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let availableWidth = max(settings.pageWidth - settings.horizontalInset * 2, 1)

        // 1. 构建行（字符级贪心，段落 \n 强制换行）
        let chars = Array(text)
        var lines: [(start: Int, end: Int)] = []
        var i = 0
        while i < chars.count {
            var lineWidth: CGFloat = 0
            var j = i
            while j < chars.count {
                let c = chars[j]
                if c == "\n" { break }
                let w = charWidth(c, attrs: attrs)
                if lineWidth + w > availableWidth && j > i { break }
                lineWidth += w
                j += 1
            }
            if j == i { j = i + 1 } // 超宽字符防死循环
            lines.append((i, j))
            i = j
            if i < chars.count && chars[i] == "\n" { i += 1 }
        }

        // 2. 打包成页
        let linesPerPage = settings.linesPerPage
        var pages: [ReaderPage] = []
        var pageStart = 0
        for (index, line) in lines.enumerated() {
            if (index + 1) % linesPerPage == 0 || index == lines.count - 1 {
                pages.append(ReaderPage(start: pageStart, end: line.end))
                pageStart = line.end
            }
        }
        return pages
    }

    /// 取页文本
    public static func slice(_ text: String, page: ReaderPage) -> String {
        let chars = Array(text)
        guard page.start >= 0, page.end <= chars.count, page.start <= page.end else { return "" }
        return String(chars[page.start..<page.end])
    }

    private static func charWidth(_ c: Character, attrs: [NSAttributedString.Key: Any]) -> CGFloat {
        (String(c) as NSString).size(withAttributes: attrs).width
    }
}
