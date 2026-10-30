import Foundation

/// RSS 源 JSON 解析（订阅规则应用用；数组或单个对象，宽容模式）。
public enum RssSourceImporter {

    public static func parse(_ json: String) -> [RssSource] {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) else { return [] }
        let items: [Any]
        if let arr = obj as? [Any] {
            items = arr
        } else {
            items = [obj]
        }
        return items.compactMap { buildSource($0) }
    }

    private static func buildSource(_ any: Any) -> RssSource? {
        guard let dict = any as? [String: Any],
              let url = dict["sourceUrl"] as? String, !url.isEmpty else { return nil }
        var s = RssSource()
        s.sourceUrl = url
        s.sourceName = dict["sourceName"] as? String ?? url
        s.sourceIcon = dict["sourceIcon"] as? String ?? ""
        s.sourceGroup = dict["sourceGroup"] as? String
        s.enabled = dict["enabled"] as? Bool ?? true
        s.ruleArticles = dict["ruleArticles"] as? String
        s.ruleTitle = dict["ruleTitle"] as? String
        s.ruleLink = dict["ruleLink"] as? String
        s.ruleContent = dict["ruleContent"] as? String
        s.ruleNextPage = dict["ruleNextPage"] as? String
        s.searchUrl = dict["searchUrl"] as? String
        return s
    }
}
