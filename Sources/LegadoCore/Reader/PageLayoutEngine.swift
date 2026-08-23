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
    /// 段落间距（段尾额外高度）
    public var paragraphSpacing: CGFloat
    /// 字体设计：0 默认 / 1 衬线 / 2 等宽
    public var fontDesign: Int

    public init(
        fontSize: CGFloat = 18,
        lineHeight: CGFloat = 1.6,
        pageWidth: CGFloat = 375,
        pageHeight: CGFloat = 700,
        horizontalInset: CGFloat = 20,
        verticalInset: CGFloat = 24,
        paragraphSpacing: CGFloat = 0,
        fontDesign: Int = 0
    ) {
        self.fontSize = fontSize
        self.lineHeight = lineHeight
        self.pageWidth = pageWidth
        self.pageHeight = pageHeight
        self.horizontalInset = horizontalInset
        self.verticalInset = verticalInset
        self.paragraphSpacing = paragraphSpacing
        self.fontDesign = fontDesign
    }

    /// 每页可容纳行数（行高与 SwiftUI Text 的 `font.lineHeight + lineSpacing` 对齐，避免按页裁剪/空白）
    var linesPerPage: Int {
        #if os(macOS)
        let font = ReaderPlatformFont.systemFont(ofSize: fontSize)
        let fontLine = font.ascender - font.descender + font.leading
        #else
        let fontLine = ReaderPlatformFont.systemFont(ofSize: fontSize).lineHeight
        #endif
        let lineH = fontLine + fontSize * (lineHeight - 1)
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
        let font = font(for: settings)
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let availableWidth = max(settings.pageWidth - settings.horizontalInset * 2, 1)

        // 1. 构建行（字符级贪心，段落 \n 强制换行并保留在行尾，确保 slice 含段落边界）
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
            // 行尾若紧跟换行符则纳入本行（保留段落换行，修复正文无分段问题）
            var end = j
            if end < chars.count && chars[end] == "\n" {
                end += 1
            }
            lines.append((i, end))
            i = end
        }

        // 2. 按实际行高打包成页（段尾行额外加段落间距）
        let baseH = baseLineHeight(settings)
        let availableH = max(settings.pageHeight - settings.verticalInset * 2, baseH)
        var pages: [ReaderPage] = []
        var pageStart = 0
        var usedH: CGFloat = 0
        for (index, line) in lines.enumerated() {
            let isParagraphEnd = line.end > line.start && chars[line.end - 1] == "\n"
            let lineH = baseH + (isParagraphEnd ? max(settings.paragraphSpacing, 0) : 0)
            if index > 0, usedH + lineH > availableH {
                pages.append(ReaderPage(start: pageStart, end: lines[index - 1].end))
                pageStart = line.start
                usedH = lineH
            } else {
                usedH += lineH
            }
            if index == lines.count - 1 {
                pages.append(ReaderPage(start: pageStart, end: line.end))
            }
        }
        return pages
    }

    /// 按字体设计取测量字体（对齐 SwiftUI `.fontDesign`）
    private static func font(for settings: ReaderPageSettings) -> ReaderPlatformFont {
        #if os(macOS)
        return ReaderPlatformFont.systemFont(ofSize: settings.fontSize)
        #else
        let base = UIFont.systemFont(ofSize: settings.fontSize)
        switch settings.fontDesign {
        case 1:
            return UIFont(descriptor: base.fontDescriptor.withDesign(.serif) ?? base.fontDescriptor,
                          size: settings.fontSize)
        case 2:
            return UIFont(descriptor: base.fontDescriptor.withDesign(.monospaced) ?? base.fontDescriptor,
                          size: settings.fontSize)
        default:
            return base
        }
        #endif
    }

    /// 基础行高：font.lineHeight + lineSpacing（与 SwiftUI Text 对齐）
    private static func baseLineHeight(_ settings: ReaderPageSettings) -> CGFloat {
        #if os(macOS)
        let f = ReaderPlatformFont.systemFont(ofSize: settings.fontSize)
        return f.ascender - f.descender + f.leading + settings.fontSize * (settings.lineHeight - 1)
        #else
        return ReaderPlatformFont.systemFont(ofSize: settings.fontSize).lineHeight
            + settings.fontSize * (settings.lineHeight - 1)
        #endif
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
