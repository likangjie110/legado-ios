import Foundation

/// 本地化字符串比较（书名/作者/书源名排序）。
///
/// `String.localizedStandardCompare` 固定使用系统 locale，导致排序结果随运行环境语言变化；
/// 这里显式接收 locale，产品默认 `.current`（行为不变），测试可传固定 locale 保证可移植。
public enum LocalizedSort {
    public static func compare(
        _ lhs: String, _ rhs: String, locale: Locale = .current
    ) -> ComparisonResult {
        lhs.compare(
            rhs,
            options: [.caseInsensitive, .numeric, .widthInsensitive, .forcedOrdering],
            range: nil,
            locale: locale)
    }
}
