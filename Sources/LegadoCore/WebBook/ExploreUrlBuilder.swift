import Foundation

/// 探索 URL 拼装：把控件值（keyed by `title`，对齐 Android `infoMap`）替换进 URL 模板的 `{{title}}` 占位符。
/// 未替换的 `{{...}}` 置空。v1 支持「exploreUrl 本身即模板」的源；按钮 `action` JS 现拼的复杂源列为后续。
public enum ExploreUrlBuilder {
    public static func build(template: String, values: [String: String]) -> String {
        var out = template
        for (key, value) in values where !key.isEmpty {
            out = out.replacingOccurrences(of: "{{\(key)}}", with: value)
        }
        out = out.replacingOccurrences(of: #"\{\{[^{}]*\}\}"#, with: "", options: .regularExpression)
        return out
    }
}
