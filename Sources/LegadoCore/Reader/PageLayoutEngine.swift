import Foundation
import CoreText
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

/// 文本分页引擎：用 CoreText 排版断行（与 UITextView/TextKit 渲染同一引擎）→ 按行数打包成页。
///
/// 历史：早期实现逐字符 `NSString.size(withAttributes:)` 估宽后贪心换行，再由 TextKit 真实排版，
/// 两者在混排/字距/长词下会出现断行差异（页面留白或末行溢出）。现直接用 `CTTypesetter`
/// 按可用宽度建议断行——测量与渲染规则一致；页偏移仍是 Character 索引，对外语义不变。
public enum PageLayoutEngine {

    /// 分页
    public static func paginate(text: String, settings: ReaderPageSettings) -> [ReaderPage] {
        guard !text.isEmpty else { return [] }
        let font = font(for: settings)
        let availableWidth = max(settings.pageWidth - settings.horizontalInset * 2, 1)
        let utf16Lines = makeLines(text: text, font: font, width: availableWidth)
        guard !utf16Lines.isEmpty else { return [] }
        // CoreText 断点是 UTF-16 偏移；转回 Character 索引（API 既有语义），
        // 断点落在代理对/组合字符中间时向下取整到字符起点，不会切出半个字符。
        let charMap = characterIndexMap(text: text)
        let lines = utf16Lines.map { (start: charMap[$0.start], end: charMap[$0.end]) }
        let chars = Array(text)

        // 按实际行高打包成页（段尾行额外加段落间距）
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

    /// 按段落切分后用 CTTypesetter 断行；返回 UTF-16 范围（行尾保留 `\n`，段落边界不被拆开）。
    private static func makeLines(
        text: String,
        font: ReaderPlatformFont,
        width: CGFloat
    ) -> [(start: Int, end: Int)] {
        let ns = text as NSString
        let length = ns.length
        guard length > 0 else { return [] }
        let ctFont = CTFontCreateWithName(font.fontName as CFString, font.pointSize, nil)
        let attributed = NSAttributedString(
            string: text,
            attributes: [kCTFontAttributeName as NSAttributedString.Key: ctFont])
        let typesetter = CTTypesetterCreateWithAttributedString(attributed as CFAttributedString)

        var lines: [(start: Int, end: Int)] = []
        var paragraphStart = 0
        while paragraphStart < length {
            let searchRange = NSRange(location: paragraphStart, length: length - paragraphStart)
            let newline = ns.range(of: "\n", options: [], range: searchRange)
            let contentEnd = newline.location == NSNotFound ? length : newline.location
            let paragraphEnd = newline.location == NSNotFound ? length : newline.location + 1
            if paragraphStart == contentEnd {
                // 空段落（连续换行）：单个换行占一行
                lines.append((paragraphStart, paragraphEnd))
            } else {
                var lineStart = paragraphStart
                while lineStart < contentEnd {
                    let suggested = CTTypesetterSuggestLineBreak(typesetter, lineStart, Double(width))
                    // 极窄宽度下可能建议 0 字符：至少前进一个组合字符，避免切开代理对/组合序列
                    let step = max(ns.rangeOfComposedCharacterSequence(at: lineStart).length, 1)
                    var lineEnd = lineStart + max(suggested, step)
                    if lineEnd >= contentEnd {
                        // 段落最后一行：把换行符保留在行尾
                        lineEnd = paragraphEnd
                    }
                    lines.append((lineStart, lineEnd))
                    lineStart = lineEnd
                }
            }
            paragraphStart = paragraphEnd
        }
        return lines
    }

    /// UTF-16 偏移 → Character 索引（代理对/组合字符中间位置映射到所属字符起点）
    private static func characterIndexMap(text: String) -> [Int] {
        let utf16Count = text.utf16.count
        var map = [Int](repeating: 0, count: utf16Count + 1)
        var charIndex = 0
        var utf16Pos = 0
        for character in text {
            let units = String(character).utf16.count
            for offset in 0..<units {
                map[utf16Pos + offset] = charIndex
            }
            utf16Pos += units
            charIndex += 1
            map[utf16Pos] = charIndex
        }
        return map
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
}
