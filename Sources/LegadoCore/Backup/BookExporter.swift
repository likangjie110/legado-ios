import Foundation
import ZIPFoundation

/// 书籍导出（移植 Android `ExportBookService` 的 TXT/EPUB 分支 v1）。
/// 纯逻辑可测：TXT 拼接；EPUB 用 ZIPFoundation 生成标准容器（mimetype/OPF/章节 XHTML）。
public enum BookExporter {

    public enum BookExportError: Error {
        case archiveCreateFailed
    }

    /// 导出单本书为 TXT 文本。
    /// - Parameters:
    ///   - book: 书籍（书名/作者/简介作头部）
    ///   - chapters: 章节列表（按 index 排序输出）
    ///   - contentProvider: 按章节取正文（返回 nil 或空串则跳过该章）
    ///   - includeChapterNames: 是否输出章节名行
    ///   - replaceRules: 启用中的替换规则（净化正文，按书开关决定是否生效）
    ///   - useReplaceRule: 该书是否启用替换净化
    public static func exportTxt(
        book: Book,
        chapters: [Chapter],
        contentProvider: (Chapter) -> String?,
        includeChapterNames: Bool = true,
        replaceRules: [ReplaceRule] = [],
        useReplaceRule: Bool = true
    ) -> String {
        var headerParts: [String] = []
        if !book.name.isEmpty { headerParts.append(book.name) }
        if !book.author.isEmpty { headerParts.append(book.author) }
        if let intro = book.intro, !intro.isEmpty { headerParts.append(intro) }
        let header = headerParts.joined(separator: "\n")

        var body: [String] = []
        for chapter in chapters.sorted(by: { $0.index < $1.index }) {
            guard let raw = contentProvider(chapter), !raw.isEmpty else { continue }
            var content = raw
            if useReplaceRule, !replaceRules.isEmpty {
                content = ContentProcessor.apply(raw, rules: replaceRules, isTitle: false, book: book)
            }
            if includeChapterNames, !chapter.title.isEmpty {
                body.append(chapter.title)
            }
            body.append(content)
        }
        let text = body.joined(separator: "\n\n")
        if header.isEmpty { return text }
        return text.isEmpty ? header : header + "\n\n" + text
    }

    // MARK: - EPUB（P2 v1）

    /// 导出单本书为 EPUB 数据（标准容器：mimetype 首项不压缩 + container.xml + content.opf + 章节 XHTML）。
    public static func exportEpub(
        book: Book,
        chapters: [Chapter],
        contentProvider: (Chapter) -> String?,
        includeChapterNames: Bool = true,
        replaceRules: [ReplaceRule] = [],
        useReplaceRule: Bool = true
    ) throws -> Data {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("epub-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let zipURL = dir.appendingPathComponent("book.epub")
        guard let archive = Archive(url: zipURL, accessMode: .create) else {
            throw BookExportError.archiveCreateFailed
        }

        // 写入阶段包在内层作用域：Archive 无 close()，靠 deinit 落中央目录，须先释放再读文件
        do {
            // 1. mimetype（EPUB 规范：第一项且不压缩）
            let mimetype = Data("application/epub+zip".utf8)
            try archive.addEntry(with: "mimetype", type: .file, uncompressedSize: Int64(mimetype.count),
                                 compressionMethod: .none) { position, size in
                mimetype.subdata(in: Int(position)..<Int(position) + size)
            }
            // 2. container.xml
            try archive.addEntry(with: "META-INF/container.xml", type: .file,
                                 uncompressedSize: Int64(containerXML.count),
                                 compressionMethod: .deflate) { position, size in
                containerXML.subdata(in: Int(position)..<Int(position) + size)
            }
            // 3. 章节 XHTML
            var chapterHTMLs: [String] = []
            for chapter in chapters.sorted(by: { $0.index < $1.index }) {
                guard let raw = contentProvider(chapter), !raw.isEmpty else { continue }
                var content = raw
                if useReplaceRule, !replaceRules.isEmpty {
                    content = ContentProcessor.apply(raw, rules: replaceRules, isTitle: false, book: book)
                }
                let title = includeChapterNames && !chapter.title.isEmpty ? chapter.title : ""
                chapterHTMLs.append(chapterXHTML(title: title, body: content))
            }
            for (i, html) in chapterHTMLs.enumerated() {
                let data = Data(html.utf8)
                try archive.addEntry(with: "OEBPS/Text/chapter-\(i).xhtml", type: .file,
                                     uncompressedSize: Int64(data.count),
                                     compressionMethod: .deflate) { position, size in
                    data.subdata(in: Int(position)..<Int(position) + size)
                }
            }
            // 4. content.opf（manifest + spine）
            let opf = contentOPF(book: book, count: chapterHTMLs.count)
            let opfData = Data(opf.utf8)
            try archive.addEntry(with: "OEBPS/content.opf", type: .file,
                                 uncompressedSize: Int64(opfData.count),
                                 compressionMethod: .deflate) { position, size in
                opfData.subdata(in: Int(position)..<Int(position) + size)
            }
        }
        return try Data(contentsOf: zipURL)
    }

    // MARK: - EPUB 模板

    private static var containerXML: Data {
        Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles>
            <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
          </rootfiles>
        </container>
        """.utf8)
    }

    private static func contentOPF(book: Book, count: Int) -> String {
        let manifest = (0..<count).map { i in
            "    <item id=\"chapter-\(i)\" href=\"Text/chapter-\(i).xhtml\" media-type=\"application/xhtml+xml\"/>"
        }.joined(separator: "\n")
        let spine = (0..<count).map { i in
            "    <itemref idref=\"chapter-\(i)\"/>"
        }.joined(separator: "\n")
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="bookid">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:identifier id="bookid">urn:uuid:\(UUID().uuidString.lowercased())</dc:identifier>
            <dc:title>\(escapeXML(book.name.isEmpty ? "未命名" : book.name))</dc:title>
            <dc:creator>\(escapeXML(book.author))</dc:creator>
            <dc:language>zh-CN</dc:language>
          </metadata>
          <manifest>
        \(manifest)
          </manifest>
          <spine>
        \(spine)
          </spine>
        </package>
        """
    }

    private static func chapterXHTML(title: String, body: String) -> String {
        let paragraphs = body.components(separatedBy: "\n")
            .map { escapeXML($0) }
            .filter { !$0.isEmpty }
            .map { "  <p>\($0)</p>" }
            .joined(separator: "\n")
        let titleHTML = title.isEmpty ? "" : "  <h2>\(escapeXML(title))</h2>\n"
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE html>
        <html xmlns="http://www.w3.org/1999/xhtml">
        <head><title>\(escapeXML(title))</title></head>
        <body>
        \(titleHTML)\(paragraphs)
        </body>
        </html>
        """
    }

    private static func escapeXML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
