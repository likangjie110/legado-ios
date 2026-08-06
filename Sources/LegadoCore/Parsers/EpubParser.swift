import Foundation
import ZIPFoundation
import Fuzi

/// EPUB 章节
public struct EpubChapter: Equatable {
    public var title: String
    /// 相对 OPF 的 href（含锚点则去掉）
    public var href: String
    /// XHTML 内容（阅读器渲染用）
    public var content: String
    public var index: Int
}

/// EPUB 解析结果
public struct EpubBook: Equatable {
    public var title: String
    public var author: String
    public var chapters: [EpubChapter]
}

public enum EpubParserError: Error, Equatable {
    case invalidEpub
    case missingContainer
    case missingOpf
}

/// EPUB 解析器（Swift 重写，移植 Android modules/book 的 epublib 语义）。
///
/// 流程：container.xml → OPF（metadata/manifest/spine）→ EPUB3 nav 或 EPUB2 NCX 目录 →
/// 按 spine 顺序提取各章节 XHTML。
///
/// Fuzi 3.1.3 的 XPath 不支持命名空间，故解析前做命名空间扁平化
/// （移除 xmlns 声明与前缀，如 `dc:title` → `title`）。
public enum EpubParser {

    public static func parse(url: URL) throws -> EpubBook {
        try parse(data: Data(contentsOf: url))
    }

    public static func parse(data: Data) throws -> EpubBook {
        guard let archive = Archive(data: data, accessMode: .read) else {
            throw EpubParserError.invalidEpub
        }
        guard let containerData = try readEntry("META-INF/container.xml", in: archive),
              let containerDoc = parseXML(containerData) else {
            throw EpubParserError.missingContainer
        }
        guard let opfPath = containerDoc.xpath("//rootfile/@full-path").first?.stringValue else {
            throw EpubParserError.missingContainer
        }
        guard let opfData = try readEntry(opfPath, in: archive),
              let opfDoc = parseXML(opfData) else {
            throw EpubParserError.missingOpf
        }
        let baseDir = (opfPath as NSString).deletingLastPathComponent

        let title = opfDoc.xpath("//title").first?.stringValue ?? ""
        let author = opfDoc.xpath("//creator").first?.stringValue ?? ""

        // manifest: id → (href, mediaType, properties)
        var manifest: [String: (href: String, mediaType: String, properties: String)] = [:]
        for item in opfDoc.xpath("//manifest/item") {
            guard let id = item.attributes["id"], let href = item.attributes["href"] else { continue }
            manifest[id] = (href, item.attributes["media-type"] ?? "", item.attributes["properties"] ?? "")
        }
        // spine: idref 顺序
        var spine: [String] = []
        for ref in opfDoc.xpath("//spine/itemref") {
            if let idref = ref.attributes["idref"] { spine.append(idref) }
        }

        // TOC：EPUB3 nav（properties=nav）优先，否则 EPUB2 NCX
        var tocMap: [String: String] = [:] // href → title
        if let nav = manifest.values.first(where: { $0.properties.contains("nav") }),
           let navData = try readEntry(resolvePath(nav.href, baseDir: baseDir), in: archive),
           let navDoc = parseXML(navData) {
            for a in navDoc.xpath("//a") {
                if let href = a.attributes["href"] {
                    let clean = href.split(separator: "#").first.map(String.init) ?? href
                    let label = a.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !label.isEmpty { tocMap[clean] = label }
                }
            }
        } else if let ncx = manifest.values.first(where: { $0.mediaType.contains("dtbncx") }),
                  let ncxData = try readEntry(resolvePath(ncx.href, baseDir: baseDir), in: archive),
                  let ncxDoc = parseXML(ncxData) {
            // navPoint 转为子文档查询（避免元素级 xpath 限制）
            for np in ncxDoc.xpath("//navPoint") {
                guard let npDoc = try? Fuzi.XMLDocument(string: np.rawXML) else { continue }
                let label = npDoc.xpath("//navLabel/text").first?.stringValue ?? ""
                let src = npDoc.xpath("//content/@src").first?.stringValue ?? ""
                let clean = src.split(separator: "#").first.map(String.init) ?? src
                if !label.isEmpty { tocMap[clean] = label }
            }
        }

        // 章节：按 spine 顺序
        var chapters: [EpubChapter] = []
        for (index, idref) in spine.enumerated() {
            guard let item = manifest[idref],
                  item.mediaType.contains("html") || item.mediaType.contains("xhtml") else { continue }
            guard let htmlData = try readEntry(resolvePath(item.href, baseDir: baseDir), in: archive) else { continue }
            let html = String(data: htmlData, encoding: .utf8) ?? ""
            let cleanHref = item.href.split(separator: "#").first.map(String.init) ?? item.href
            var chapterTitle = tocMap[cleanHref] ?? ""
            if chapterTitle.isEmpty {
                chapterTitle = extractFirstHeading(html)
            }
            chapters.append(EpubChapter(title: chapterTitle, href: item.href, content: html, index: index))
        }
        return EpubBook(title: title, author: author, chapters: chapters)
    }

    // MARK: - 私有

    private static func readEntry(_ path: String, in archive: Archive) throws -> Data? {
        guard let entry = archive[path] else { return nil }
        var data = Data()
        _ = try archive.extract(entry, consumer: { chunk in data.append(chunk) })
        return data
    }

    private static func resolvePath(_ href: String, baseDir: String) -> String {
        guard !baseDir.isEmpty else { return href }
        return baseDir + "/" + href
    }

    /// 解析 XML（先做命名空间扁平化）
    private static func parseXML(_ data: Data) -> Fuzi.XMLDocument? {
        guard let s = String(data: data, encoding: .utf8) else { return nil }
        return try? Fuzi.XMLDocument(string: flattenNamespaces(s), encoding: .utf8)
    }

    /// 命名空间扁平化：移除 xmlns 声明与前缀（Fuzi XPath 不支持命名空间）
    static func flattenNamespaces(_ xml: String) -> String {
        var s = xml
        s = s.replacingOccurrences(
            of: #"xmlns:[a-zA-Z0-9]+="[^"]*""#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(
            of: #"xmlns="[^"]*""#, with: "", options: .regularExpression)
        // 元素前缀：<dc:title> → <title>
        s = s.replacingOccurrences(
            of: #"(</?)([a-zA-Z0-9]+):([a-zA-Z0-9]+)"#, with: "$1$3", options: .regularExpression)
        // 属性前缀：xml:lang= 等 → lang=
        s = s.replacingOccurrences(
            of: #"(^|\s)([a-zA-Z0-9]+):([a-zA-Z0-9]+)="#, with: "$1$3=", options: .regularExpression)
        return s
    }

    private static func extractFirstHeading(_ html: String) -> String {
        guard let doc = try? Fuzi.HTMLDocument(string: html, encoding: .utf8) else { return "" }
        for h in ["h1", "h2", "h3"] {
            if let title = (try? doc.xpath("//\(h)"))?.first?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
               !title.isEmpty {
                return title
            }
        }
        return ""
    }
}
