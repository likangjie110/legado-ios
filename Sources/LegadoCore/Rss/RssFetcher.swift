import Foundation

/// 轻量 RSS 抓取（v1：标准 RSS 2.0 / Atom）。
/// Android 的 ruleArticles 自定义规则解析复杂，v1 直接解析标准格式；自定义规则源走后续阶段。
public enum RssFetcher {

    /// 抓取并解析订阅源，返回文章列表（不含正文，正文由文章阅读时拉取）
    public static func fetch(url: String, client: HttpClient) async throws -> [RssArticle] {
        let text = try await BookSourceImporter.fetchText(url: url, client: client)
        return parse(text, origin: url)
    }

    /// 抓取一页并解析，返回「文章列表 + 下一页 URL（标准 `<link rel="next">` / `<atom:link rel="next">`）」。
    /// 自定义 `ruleNextPage` 规则解析留作后续（v1 只走标准格式）。
    public static func fetchPage(url: String, client: HttpClient) async throws -> ([RssArticle], String?) {
        let text = try await BookSourceImporter.fetchText(url: url, client: client)
        let next = nextPageLink(from: text)
        return (parse(text, origin: url), next)
    }

    /// 提取标准 feed 的下一页链接：`<atom:link rel="next" href>` 或 `<link rel="next" href>`（属性顺序不限）。
    public static func nextPageLink(from xml: String) -> String? {
        let patterns = [
            "<atom:link\\b[^>]*rel=[\"']next[\"'][^>]*href=[\"']([^\"']+)[\"']",
            "<link\\b[^>]*rel=[\"']next[\"'][^>]*href=[\"']([^\"']+)[\"']",
            "<atom:link\\b[^>]*href=[\"']([^\"']+)[\"'][^>]*rel=[\"']next[\"']",
            "<link\\b[^>]*href=[\"']([^\"']+)[\"'][^>]*rel=[\"']next[\"']",
        ]
        for pattern in patterns {
            if let m = firstMatch(pattern, in: xml) { return decodeEntities(m) }
        }
        return nil
    }

    /// 解析 RSS 2.0 / Atom 文本 → [RssArticle]
    public static func parse(_ xml: String, origin: String) -> [RssArticle] {
        let itemBlocks = extractBlocks(xml, tag: "item") + extractBlocks(xml, tag: "entry")
        var seen = Set<String>()
        return itemBlocks.enumerated().compactMap { index, block in
            var article = RssArticle()
            article.origin = origin
            article.title = tagText(block, tag: "title").trimmingCharacters(in: .whitespacesAndNewlines)
            article.link = linkOf(block)
            article.description = tagText(block, tag: "description").trimmingCharacters(in: .whitespacesAndNewlines)
            article.image = imageURL(in: block)
            article.pubDate = tagText(block, tag: "pubDate").trimmingCharacters(in: .whitespacesAndNewlines)
            if article.pubDate?.isEmpty ?? true {
                article.pubDate = tagText(block, tag: "published").trimmingCharacters(in: .whitespacesAndNewlines)
            }
            article.order = Int64(index)
            article.read = false
            guard !article.title.isEmpty || !article.link.isEmpty else { return nil }
            // 去重（Atom 可能同时匹配 item/entry 的边界情况）
            guard seen.insert("\(article.link)|\(article.title)").inserted else { return nil }
            return article
        }
    }

    // MARK: - 私有

    /// 封面图地址：Media RSS（`media:thumbnail` / 图片型 `media:content`）、`itunes:image`、
    /// 图片型 `enclosure`，或 item 块内首个 `<img src>`（description 里的原生 HTML）。
    /// 只返回绝对地址；相对地址留给后续版本（当前列表/卡片遇到无效地址会落到占位块）。
    static func imageURL(in block: String) -> String? {
        let patterns = [
            "<media:thumbnail\\b[^>]*url=[\"']([^\"']+)[\"']",
            "<itunes:image\\b[^>]*href=[\"']([^\"']+)[\"']",
            "<media:content\\b[^>]*(?:medium|type)=[\"']image[^\"']*[\"'][^>]*url=[\"']([^\"']+)[\"']",
            "<media:content\\b[^>]*url=[\"']([^\"']+)[\"'][^>]*(?:medium|type)=[\"']image[^\"']*[\"']",
            "<enclosure\\b[^>]*type=[\"']image/[^\"']*[\"'][^>]*url=[\"']([^\"']+)[\"']",
            "<enclosure\\b[^>]*url=[\"']([^\"']+)[\"'][^>]*type=[\"']image/[^\"']*[\"']",
            "<img\\b[^>]*src=[\"']([^\"']+)[\"']",
        ]
        for pattern in patterns {
            guard let value = firstMatch(pattern, in: block) else { continue }
            let decoded = decodeEntities(value).trimmingCharacters(in: .whitespacesAndNewlines)
            if !decoded.isEmpty { return decoded }
        }
        return nil
    }

    /// 返回首个正则匹配的捕获组 1（无匹配返回 nil）
    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        if let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
            m.numberOfRanges > 1
        {
            return ns.substring(with: m.range(at: 1))
        }
        return nil
    }

    /// 提取指定标签的块（不含自闭合）
    private static func extractBlocks(_ xml: String, tag: String) -> [String] {
        let pattern = "<\(tag)\\b[^>]*>([\\w\\W]*?)</\(tag)>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return []
        }
        let ns = xml as NSString
        return regex.matches(in: xml, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            m.numberOfRanges > 1 ? ns.substring(with: m.range(at: 1)) : nil
        }
    }

    /// 块内指定标签的文本（HTML 反转义 + 去标签）
    private static func tagText(_ block: String, tag: String) -> String {
        let pattern = "<\(tag)\\b[^>]*>([\\w\\W]*?)</\(tag)>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
            let m = regex.firstMatch(in: block, range: NSRange(location: 0, length: (block as NSString).length)),
            m.numberOfRanges > 1
        else { return "" }
        var text = (block as NSString).substring(with: m.range(at: 1))
        // 先剥离 CDATA 包裹（BBC 等源的标题/简介常用 CDATA），再剥内嵌标签
        text = text.replacingOccurrences(of: "<![CDATA[", with: "")
        text = text.replacingOccurrences(of: "]]>", with: "")
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return decodeEntities(text)
    }

    /// Atom <link href="..."> 或 RSS <link>...</link>
    private static func linkOf(_ block: String) -> String {
        let hrefPattern = "<link\\b[^>]*href=[\"']([^\"']+)[\"']"
        if let regex = try? NSRegularExpression(pattern: hrefPattern, options: [.caseInsensitive]),
            let m = regex.firstMatch(in: block, range: NSRange(location: 0, length: (block as NSString).length)),
            m.numberOfRanges > 1
        {
            return decodeEntities((block as NSString).substring(with: m.range(at: 1)))
        }
        return tagText(block, tag: "link").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 常用 HTML 实体解码（标签已在提取时剥离）
    private static func decodeEntities(_ s: String) -> String {
        var out = s
        let map = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&apos;": "'", "&nbsp;": " "]
        for (k, v) in map {
            out = out.replacingOccurrences(of: k, with: v)
        }
        // 数字实体 &#xxx; 与 &#xXX;
        if let regex = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);", options: [.caseInsensitive]) {
            let ns = out as NSString
            let matches = regex.matches(in: out, range: NSRange(location: 0, length: ns.length))
            for m in matches.reversed() {
                let isHex = ns.substring(with: m.range(at: 1)).lowercased() == "x"
                let numStr = ns.substring(with: m.range(at: 2))
                let value = isHex ? Int(numStr, radix: 16) : Int(numStr)
                if let value, let scalar = UnicodeScalar(value) {
                    out = (out as NSString).replacingCharacters(in: m.range, with: String(scalar))
                }
            }
        }
        return out
    }
}
