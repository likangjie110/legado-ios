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
