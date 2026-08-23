import Foundation

/// 通用导入服务（等价 Android OnLineImportActivity 的分派导入）：按识别类型写入对应仓库。
/// 纯逻辑可测（注入 in-memory 仓库）。
public struct ImportService {
    public let sources: BookSourceRepository
    public let rss: RssRepository
    public let search: SearchRepository
    public let system: SystemRepository

    public init(sources: BookSourceRepository, rss: RssRepository,
                search: SearchRepository, system: SystemRepository) {
        self.sources = sources
        self.rss = rss
        self.search = search
        self.system = system
    }

    /// 按识别类型导入文本，返回（类型, 数量, 错误信息）。
    @discardableResult
    public func importText(_ text: String) -> (kind: ImportKind, count: Int, error: String?) {
        let kind = ImportRecognizer.recognize(text)
        switch kind {
        case .bookSource:
            let list = BookSourceImporter.parse(text)
            guard !list.isEmpty else { return (kind, 0, "未解析到有效书源") }
            for s in list { try? sources.saveSource(s) }
            return (kind, list.count, nil)
        case .rssSource:
            let list = RssSourceImporter.parse(text)
            guard !list.isEmpty else { return (kind, 0, "未解析到有效 RSS 源") }
            for s in list { try? rss.saveSource(s) }
            return (kind, list.count, nil)
        case .replaceRule:
            let list = decodeArray(ReplaceRule.self, from: text)
            guard !list.isEmpty else { return (kind, 0, "未解析到替换规则") }
            for r in list { try? search.saveReplaceRule(r) }
            return (kind, list.count, nil)
        case .txtTocRule:
            let list = decodeArray(TxtTocRule.self, from: text)
            guard !list.isEmpty else { return (kind, 0, "未解析到 TXT 目录规则") }
            for r in list { try? system.saveTxtTocRule(r) }
            return (kind, list.count, nil)
        case .dictRule:
            let list = decodeArray(DictRule.self, from: text)
            guard !list.isEmpty else { return (kind, 0, "未解析到词典规则") }
            for r in list { try? system.saveDictRule(r) }
            return (kind, list.count, nil)
        case .httpTTS:
            let list = decodeArray(HttpTTS.self, from: text)
            guard !list.isEmpty else { return (kind, 0, "未解析到 HTTP TTS 配置") }
            for r in list { try? system.saveTTS(r) }
            return (kind, list.count, nil)
        case .unknown:
            return (kind, 0, "无法识别的导入内容")
        }
    }

    /// 数组解码（兼容单个对象包装为数组）
    private func decodeArray<T: Decodable>(_ type: T.Type, from text: String) -> [T] {
        guard let data = text.data(using: .utf8) else { return [] }
        if let arr = try? JSONDecoder().decode([T].self, from: data) { return arr }
        if let single = try? JSONDecoder().decode(T.self, from: data) { return [single] }
        return []
    }
}
