import Foundation

/// 书源 JSON 导入（legado 书源格式：数组或单个对象；rule 字段为 JSON 对象需字符串化）。
public enum BookSourceImporter {

    /// 解析书源 JSON（数组或单个对象）→ [BookSource]
    public static func parse(_ json: String) -> [BookSource] {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) else { return [] }
        let items: [Any]
        if let array = obj as? [Any] {
            items = array
        } else {
            items = [obj]
        }
        return items.compactMap { buildSource($0) }
    }

    /// 书源列表 → JSON 字符串（导出）
    public static func export(_ sources: [BookSource]) -> String {
        let dicts = sources.map { sourceToDict($0) }
        guard let data = try? JSONSerialization.data(withJSONObject: dicts, options: [.prettyPrinted, .sortedKeys]) else {
            return "[]"
        }
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    // MARK: - 私有

    private static func buildSource(_ obj: Any) -> BookSource? {
        guard let dict = obj as? [String: Any] else { return nil }
        var s = BookSource()
        s.bookSourceUrl = str(dict["bookSourceUrl"]) ?? ""
        guard !s.bookSourceUrl.isEmpty else { return nil }
        s.bookSourceName = str(dict["bookSourceName"]) ?? ""
        s.bookSourceGroup = str(dict["bookSourceGroup"])
        s.bookSourceType = int(dict["bookSourceType"])
        s.bookUrlPattern = str(dict["bookUrlPattern"])
        s.customOrder = int(dict["customOrder"])
        s.enabled = bool(dict["enabled"], default: true)
        s.enabledExplore = bool(dict["enabledExplore"], default: true)
        s.jsLib = str(dict["jsLib"])
        s.enabledCookieJar = dict["enabledCookieJar"].flatMap { bool($0, default: false) }
        s.concurrentRate = str(dict["concurrentRate"])
        s.header = str(dict["header"])
        s.loginUrl = str(dict["loginUrl"])
        s.loginUi = str(dict["loginUi"])
        s.loginCheckJs = str(dict["loginCheckJs"])
        s.coverDecodeJs = str(dict["coverDecodeJs"])
        s.bookSourceComment = str(dict["bookSourceComment"])
        s.variableComment = str(dict["variableComment"])
        s.lastUpdateTime = int(dict["lastUpdateTime"])
        s.respondTime = int(dict["respondTime"])
        s.weight = int(dict["weight"])
        s.exploreUrl = str(dict["exploreUrl"])
        s.exploreScreen = str(dict["exploreScreen"])
        s.ruleExplore = rule(dict["ruleExplore"])
        s.searchUrl = str(dict["searchUrl"])
        s.ruleSearch = rule(dict["ruleSearch"])
        s.ruleBookInfo = rule(dict["ruleBookInfo"])
        s.coverRule = rule(dict["coverRule"])
        s.ruleToc = rule(dict["ruleToc"])
        s.ruleContent = rule(dict["ruleContent"])
        s.ruleReview = rule(dict["ruleReview"])
        s.eventListener = bool(dict["eventListener"], default: false)
        s.customButton = bool(dict["customButton"], default: false)
        return s
    }

    /// 规则字段：字符串原样；对象/数组序列化为 JSON 字符串
    private static func rule(_ value: Any?) -> String? {
        if let s = value as? String { return s }
        if let v = value, JSONSerialization.isValidJSONObject(v),
           let data = try? JSONSerialization.data(withJSONObject: v) {
            return String(data: data, encoding: .utf8)
        }
        return nil
    }

    private static func str(_ value: Any?) -> String? {
        if let s = value as? String { return s }
        if let n = value as? NSNumber { return n.stringValue }
        return nil
    }

    private static func int(_ value: Any?) -> Int64 {
        if let n = value as? NSNumber { return n.int64Value }
        if let s = value as? String { return Int64(s) ?? 0 }
        return 0
    }

    private static func bool(_ value: Any?, default d: Bool) -> Bool {
        if let b = value as? Bool { return b }
        if let n = value as? NSNumber { return n.boolValue }
        if let s = value as? String { return s == "true" || s == "1" }
        return d
    }

    // MARK: - 导出

    private static func sourceToDict(_ s: BookSource) -> [String: Any] {
        var d: [String: Any] = [:]
        d["bookSourceUrl"] = s.bookSourceUrl
        d["bookSourceName"] = s.bookSourceName
        d["bookSourceGroup"] = s.bookSourceGroup
        d["bookSourceType"] = s.bookSourceType
        d["bookUrlPattern"] = s.bookUrlPattern
        d["customOrder"] = s.customOrder
        d["enabled"] = s.enabled
        d["enabledExplore"] = s.enabledExplore
        d["jsLib"] = s.jsLib
        d["enabledCookieJar"] = s.enabledCookieJar
        d["concurrentRate"] = s.concurrentRate
        d["header"] = s.header
        d["loginUrl"] = s.loginUrl
        d["loginUi"] = s.loginUi
        d["loginCheckJs"] = s.loginCheckJs
        d["coverDecodeJs"] = s.coverDecodeJs
        d["bookSourceComment"] = s.bookSourceComment
        d["variableComment"] = s.variableComment
        d["lastUpdateTime"] = s.lastUpdateTime
        d["respondTime"] = s.respondTime
        d["weight"] = s.weight
        d["exploreUrl"] = s.exploreUrl
        d["exploreScreen"] = s.exploreScreen
        d["ruleExplore"] = s.ruleExplore.flatMap { parseJSON($0) } ?? ""
        d["searchUrl"] = s.searchUrl
        d["ruleSearch"] = s.ruleSearch.flatMap { parseJSON($0) } ?? ""
        d["ruleBookInfo"] = s.ruleBookInfo.flatMap { parseJSON($0) } ?? ""
        d["coverRule"] = s.coverRule
        d["ruleToc"] = s.ruleToc.flatMap { parseJSON($0) } ?? ""
        d["ruleContent"] = s.ruleContent.flatMap { parseJSON($0) } ?? ""
        d["ruleReview"] = s.ruleReview.flatMap { parseJSON($0) } ?? ""
        d["eventListener"] = s.eventListener
        d["customButton"] = s.customButton
        return d
    }

    private static func parseJSON(_ s: String) -> Any? {
        guard let data = s.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data))
    }
}

// MARK: - 导入结果与错误

/// 书源导入结果汇总（对齐 Android「导入 N 个书源（新增 X，更新 Y）」）。
public struct BookSourceImportResult: Equatable {
    /// 本次新增（bookSourceUrl 原先不存在）
    public var newCount: Int
    /// 覆盖更新
    public var updatedCount: Int
    /// 导入总数（新增 + 更新）
    public var totalCount: Int { newCount + updatedCount }

    public init(newCount: Int = 0, updatedCount: Int = 0) {
        self.newCount = newCount
        self.updatedCount = updatedCount
    }
}

/// 书源导入错误（UI 直接展示 errorDescription）。
public enum BookSourceImportError: Error, Equatable, LocalizedError {
    case invalidURL(String)
    case networkError(String)
    case badStatus(Int)
    case noValidSources
    case repositoryError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "无效的导入地址（需 http/https）"
        case .networkError(let message):
            return "网络请求失败：\(message)"
        case .badStatus(let code):
            return "服务器返回错误（HTTP \(code)）"
        case .noValidSources:
            return "未解析到有效书源"
        case .repositoryError(let message):
            return "保存书源失败：\(message)"
        }
    }
}

// MARK: - 网络导入 / 二维码导入

extension BookSourceImporter {

    /// 是否为合法的书源导入地址（http/https 开头，容忍首尾空白）。
    public static func isImportURL(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.hasPrefix("http://") || t.hasPrefix("https://")
    }

    /// 抓取 URL 文本：原始字节 + 自动编码探测（TextDecoder，覆盖 GBK 等乱码场景）。
    public static func fetchText(url: String, client: HttpClient) async throws -> String {
        guard isImportURL(url) else { throw BookSourceImportError.invalidURL(url) }
        let data: Data
        let code: Int
        do {
            (data, code) = try await client.rawData(url: url)
        } catch {
            throw BookSourceImportError.networkError(error.localizedDescription)
        }
        guard (200..<300).contains(code) else { throw BookSourceImportError.badStatus(code) }
        return TextDecoder.decode(data)
    }

    /// 网络导入：抓取 → 解析 → 去重入库（upsert）→ 汇总。
    public static func importFromNetwork(
        url: String,
        client: HttpClient,
        repo: BookSourceRepository
    ) async throws -> BookSourceImportResult {
        let text = try await fetchText(url: url, client: client)
        return try importFromJSON(text, repo: repo)
    }

    /// 解析书源 JSON（不写库）——导入预览用；无有效书源抛 `noValidSources`。
    public static func parsedFromJSON(_ json: String) throws -> [BookSource] {
        let parsed = parse(json)
        guard !parsed.isEmpty else { throw BookSourceImportError.noValidSources }
        return parsed
    }

    /// 入库已解析的书源（新增/更新统计）——预览确认后调用。
    public static func importParsed(
        _ parsed: [BookSource],
        repo: BookSourceRepository
    ) throws -> BookSourceImportResult {
        guard !parsed.isEmpty else { throw BookSourceImportError.noValidSources }

        let existing: Set<String>
        do {
            existing = Set(try repo.allSources().map(\.bookSourceUrl))
        } catch {
            throw BookSourceImportError.repositoryError(error.localizedDescription)
        }

        var result = BookSourceImportResult()
        for source in parsed {
            if existing.contains(source.bookSourceUrl) {
                result.updatedCount += 1
            } else {
                result.newCount += 1
            }
            do {
                try repo.saveSource(source)
            } catch {
                throw BookSourceImportError.repositoryError(error.localizedDescription)
            }
        }
        return result
    }

    /// 直接解析导入（二维码 JSON 内容 / 粘贴 / 文件导入共用）。
    public static func importFromJSON(
        _ json: String,
        repo: BookSourceRepository
    ) throws -> BookSourceImportResult {
        try importParsed(parsedFromJSON(json), repo: repo)
    }

    /// 二维码内容路由：http(s) 开头 → 网络导入；否则按 JSON 直接解析。
    public static func importScanned(
        _ content: String,
        client: HttpClient,
        repo: BookSourceRepository
    ) async throws -> BookSourceImportResult {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if isImportURL(trimmed) {
            return try await importFromNetwork(url: trimmed, client: client, repo: repo)
        }
        return try importFromJSON(trimmed, repo: repo)
    }
}
