import Foundation
import SwiftSoup

/// 本地书籍导入结果
public struct ImportedLocalBook: Equatable {
    public var book: Book
    public var chapters: [Chapter]
    /// 章节正文（与 chapters 按 index 对应；EPUB 已转纯文本）
    public var contents: [String]
}

public enum LocalBookError: Error, Equatable {
    case unsupportedFormat(String)
    case emptyFile
}

/// 本地书籍导入（TXT/EPUB → Book + Chapters + 正文）。
///
/// - TXT：TextDecoder 编码探测 → TxtParser（TxtTocRule 目录）
/// - EPUB：EpubParser → spine 章节，XHTML 转纯文本
public enum LocalBookImporter {

    public static func importFile(
        url: URL,
        tocRules: [TxtTocRule] = [],
        engine: (any JSScriptExecutor)? = nil,
        splitLongChapters: Int = 0
    ) throws -> ImportedLocalBook {
        let ext = url.pathExtension.lowercased()
        let data = try Data(contentsOf: url)
        guard !data.isEmpty else { throw LocalBookError.emptyFile }
        switch ext {
        case "txt", "text", "log", "markdown", "md":
            return try importTxt(
                data: data, fileURL: url, tocRules: tocRules, engine: engine,
                splitLongChapters: splitLongChapters)
        case "epub":
            return try importEpub(data: data, fileURL: url)
        default:
            throw LocalBookError.unsupportedFormat(ext)
        }
    }

    // MARK: - TXT

    private static func importTxt(
        data: Data,
        fileURL: URL,
        tocRules: [TxtTocRule],
        engine: (any JSScriptExecutor)?,
        splitLongChapters: Int
    ) throws -> ImportedLocalBook {
        let (text, encoding) = TextDecoder.decodeWithEncoding(data)
        var ranges = TxtParser.parse(text: text, rules: tocRules, engine: engine)
        // 导入时可选拆分长章节（默认关闭，保持既有导入结果不变）
        if splitLongChapters > 0 {
            ranges = TxtChapterSplitter.split(ranges, maxChars: splitLongChapters, text: text)
        }
        // 字符偏移 → 原文件字节偏移（前缀和）；解码已剥离 BOM，需补回其字节长度，
        // 否则按 chapter.start/end 从原文件回读会整体错位（UTF-8 差 3 字节 / UTF-16 差 2 字节）。
        let bomOffset = Int64(TextDecoder.bomLength(data))
        let bytePrefix = buildBytePrefix(text: text, encoding: encoding)
        let bookUrl = fileURL.absoluteString
        var book = Book()
        book.bookUrl = bookUrl
        book.name = fileURL.deletingPathExtension().lastPathComponent
        book.author = ""
        book.origin = "loc_book"
        book.type = 0
        book.tocUrl = bookUrl
        book.totalChapterNum = Int64(ranges.count)
        book.charset = encodingName(encoding)

        var chapters: [Chapter] = []
        var contents: [String] = []
        for (i, range) in ranges.enumerated() {
            var chapter = Chapter()
            chapter.url = "\(bookUrl)#\(i)"
            chapter.title = range.title
            chapter.baseUrl = bookUrl
            chapter.bookUrl = bookUrl
            chapter.index = Int64(i)
            chapter.start = bomOffset + bytePrefix[range.start]
            chapter.end = bomOffset + bytePrefix[range.end]
            chapters.append(chapter)
            contents.append(slice(text, range.start, range.end))
        }
        if let first = chapters.first {
            book.durChapterIndex = first.index
            book.durChapterTitle = first.title
        }
        return ImportedLocalBook(book: book, chapters: chapters, contents: contents)
    }

    // MARK: - EPUB

    private static func importEpub(data: Data, fileURL: URL) throws -> ImportedLocalBook {
        let epub = try EpubParser.parse(data: data)
        let bookUrl = fileURL.absoluteString
        var book = Book()
        book.bookUrl = bookUrl
        book.name = epub.title.isEmpty ? fileURL.deletingPathExtension().lastPathComponent : epub.title
        book.author = epub.author
        book.origin = "loc_epub"
        book.type = 0
        book.tocUrl = bookUrl
        book.totalChapterNum = Int64(epub.chapters.count)

        var chapters: [Chapter] = []
        var contents: [String] = []
        for (i, ec) in epub.chapters.enumerated() {
            var chapter = Chapter()
            chapter.url = "\(bookUrl)#\(i)"
            chapter.title = ec.title.isEmpty ? "第\(i + 1)章" : ec.title
            chapter.baseUrl = bookUrl
            chapter.bookUrl = bookUrl
            chapter.index = Int64(i)
            chapters.append(chapter)
            contents.append(htmlToText(ec.content))
        }
        if let first = chapters.first {
            book.durChapterIndex = first.index
            book.durChapterTitle = first.title
        }
        return ImportedLocalBook(book: book, chapters: chapters, contents: contents)
    }

    // MARK: - 工具

    /// 按字符偏移切片（偏移与 `TxtParser` 一致，均为 NSString/UTF-16 偏移）
    private static func slice(_ text: String, _ start: Int, _ end: Int) -> String {
        let ns = text as NSString
        guard start >= 0, end <= ns.length, start <= end else { return "" }
        return ns.substring(with: NSRange(location: start, length: end - start))
    }

    /// 字符偏移 → 字节偏移前缀和（按文件编码）。
    /// 索引与 `TxtParser` 的 NSRange 对齐（UTF-16 单元）；非 BMP 字符（代理对）
    /// 的中间位置不推进字节数，保证断点不会切出半个字符的字节序列。
    static func buildBytePrefix(text: String, encoding: String.Encoding) -> [Int64] {
        let utf16Count = text.utf16.count
        var prefix = [Int64](repeating: 0, count: utf16Count + 1)
        var utf16Pos = 0
        var acc: Int64 = 0
        for scalar in text.unicodeScalars {
            let units = scalar.utf16.count
            let bytes = Int64(byteLength(of: scalar, encoding: encoding))
            if units == 1 {
                acc += bytes
                utf16Pos += 1
                prefix[utf16Pos] = acc
            } else {
                // 代理对：中间位置保持 pair 起点字节偏移（不产生半字符字节边界）
                for _ in 0..<(units - 1) {
                    utf16Pos += 1
                    prefix[utf16Pos] = acc
                }
                acc += bytes
                utf16Pos += 1
                prefix[utf16Pos] = acc
            }
        }
        return prefix
    }

    /// 单个 Unicode scalar 在指定编码下的字节数
    private static func byteLength(of scalar: Unicode.Scalar, encoding: String.Encoding) -> Int {
        let s = String(scalar)
        if let data = (s as NSString).data(using: encoding.rawValue) {
            return data.count
        }
        return s.utf8.count
    }

    private static func encodingName(_ encoding: String.Encoding) -> String {
        switch encoding {
        case .utf8: return "UTF-8"
        case .utf16LittleEndian: return "UTF-16LE"
        case .utf16BigEndian: return "UTF-16BE"
        default:
            let cf = CFStringConvertNSStringEncodingToEncoding(encoding.rawValue)
            return CFStringConvertEncodingToIANACharSetName(cf) as String? ?? "UTF-8"
        }
    }

    /// XHTML → 纯文本（保留段落换行）
    static func htmlToText(_ html: String) -> String {
        guard let doc = try? SwiftSoup.parse(html) else { return "" }
        let blocks = (try? doc.select("p, h1, h2, h3, h4, h5, h6, li, br, blockquote")) ?? Elements()
        var lines: [String] = []
        for b in blocks {
            if b.tagName() == "br" {
                if lines.last != "" { lines.append("") }
                continue
            }
            let t = ((try? b.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { lines.append(t) }
        }
        if lines.isEmpty {
            return ((try? doc.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return lines.joined(separator: "\n")
    }
}
