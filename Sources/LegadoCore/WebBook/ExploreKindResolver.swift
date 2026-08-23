import Foundation

/// 解析书源 `exploreUrl` 为分类/控件列表（B6-2 JS 求值接入点）。
///
/// - `@js:` / `<js>` 脚本经 `LegadoScriptEngine` 求值出 ruleStr（按 Android `exploreKinds()`：注入 `source`/`java` 桥）。
/// - 其它 `exploreUrl` 视为 ruleStr（JSON 数组 / 换行列表 / 单 URL）直接 `ExploreKindsParser.parse`。
public enum ExploreKindResolver {
    public static func resolve(
        exploreUrl: String?,
        bookSource: BookSource,
        context: WebBook.Context
    ) -> [ExploreKind] {
        guard let raw = exploreUrl, !raw.isEmpty else { return [] }
        let ruleStr = evalScript(raw, bookSource: bookSource, context: context) ?? raw
        return ExploreKindsParser.parse(ruleStr)
    }

    /// 若为 `@js:` / `<js>` 前缀则求值并返回字符串；否则返回 nil。
    private static func evalScript(_ raw: String, bookSource: BookSource, context: WebBook.Context) -> String? {
        let lower = raw.lowercased()
        let js: String
        if lower.hasPrefix("@js:") {
            js = String(raw.dropFirst(4))
        } else if lower.hasPrefix("<js>") {
            let s = raw.index(raw.startIndex, offsetBy: 4)
            if let end = raw.range(of: "</", options: .backwards) {
                js = String(raw[s..<end.lowerBound])
            } else {
                js = String(raw[s...])
            }
        } else {
            return nil
        }
        let bridge = SourceBridgeRegistry.bridge(for: bookSource.bookSourceUrl, client: context.client)
        let engine = LegadoScriptEngine(bridge: bridge)
        // infoMap：若脚本引用则绑定空对象（Android 全局 map 的 v1 近似）
        let value = engine.evaluate(js, bindings: ["infoMap": [String: Any]()])
        return value as? String
    }
}
