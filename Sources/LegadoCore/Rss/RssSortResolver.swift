import Foundation

/// RSS 排序分类解析（移植 Android `RssSource.sortUrls()` 的 v1 子集）。
///
/// 支持：
/// - `sortUrl` 为 JSON 对象：`{"分类名":"url", ...}` → 多分类
/// - `sortUrl` 为空：单分类（用源 URL）
/// - `sortUrl` 为单个 URL：单分类（分类名「全部」）
///
/// v1 边界：JS 动态分类（`{{js}}`/`<js>` 求值）未移植，留 v2。
public enum RssSortResolver {

    public struct Category: Equatable, Identifiable {
        public let name: String
        public let url: String
        public var id: String { url }
    }

    /// 解析分类列表。
    public static func resolve(sortUrl: String?, sourceUrl: String) -> [Category] {
        if let sortUrl, !sortUrl.isEmpty {
            if let data = sortUrl.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let categories = obj.compactMap { name, value -> Category? in
                    guard let url = value as? String, !url.isEmpty else { return nil }
                    return Category(name: name, url: url)
                }
                if !categories.isEmpty { return categories }
            }
            // 非 JSON 对象：视为单个分类 URL
            return [Category(name: "全部", url: sortUrl)]
        }
        return [Category(name: "全部", url: sourceUrl)]
    }
}
