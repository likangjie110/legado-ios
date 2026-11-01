import Foundation

/// 书源列表排序（对齐 Android `BookSourceSort`：默认/名称/URL/权重/更新时间/启用/响应时间）。
public enum BookSourceSort: Int64, CaseIterable {
    case customOrder = 0
    case name = 1
    case url = 2
    case weight = 3
    case update = 4
    case enabled = 5
    case respond = 6

    /// 排序书源列表；`ascending=false` 时整体反转（默认权重/时间类为降序在前）。
    /// locale 默认系统，测试可传固定 locale 消除宿主语言依赖。
    public func apply(
        _ sources: [BookSource], ascending: Bool = true, locale: Locale = .current
    ) -> [BookSource] {
        let sorted: [BookSource]
        switch self {
        case .customOrder:
            sorted = sources.sorted {
                ($0.customOrder, $0.bookSourceName) < ($1.customOrder, $1.bookSourceName)
            }
        case .name:
            sorted = sources.sorted {
                LocalizedSort.compare($0.bookSourceName, $1.bookSourceName, locale: locale) == .orderedAscending
            }
        case .url:
            sorted = sources.sorted { $0.bookSourceUrl < $1.bookSourceUrl }
        case .weight:
            sorted = sources.sorted { $0.weight > $1.weight }
        case .update:
            sorted = sources.sorted { $0.lastUpdateTime > $1.lastUpdateTime }
        case .enabled:
            sorted = sources.sorted {
                let l = $0.enabled ? 0 : 1
                let r = $1.enabled ? 0 : 1
                return l == r
                    ? LocalizedSort.compare($0.bookSourceName, $1.bookSourceName, locale: locale) == .orderedAscending
                    : l < r
            }
        case .respond:
            // 响应时间：快者在前；未检测（0）垫底
            sorted = sources.sorted { lhs, rhs in
                if lhs.respondTime == 0 && rhs.respondTime == 0 {
                    return LocalizedSort.compare(
                        lhs.bookSourceName, rhs.bookSourceName, locale: locale) == .orderedAscending
                }
                if lhs.respondTime == 0 { return false }
                if rhs.respondTime == 0 { return true }
                return lhs.respondTime < rhs.respondTime
            }
        }
        return ascending ? sorted : sorted.reversed()
    }
}
