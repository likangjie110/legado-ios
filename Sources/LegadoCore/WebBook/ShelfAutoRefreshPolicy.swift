import Foundation

/// 书架自动刷新到期策略（纯逻辑）。
public enum ShelfAutoRefreshPolicy {
    public static let defaultIntervalMinutes = 30
    public static let minIntervalMinutes = 5
    public static let maxIntervalMinutes = 24 * 60

    /// 夹紧会话间隔（分钟），< min 用 min，> max 用 max。
    public static func clampInterval(_ minutes: Int) -> Int {
        min(max(minutes, minIntervalMinutes), maxIntervalMinutes)
    }

    /// 是否到点刷新：从未检查（lastCheckTime <= 0）或距 now 超过 intervalMinutes。
    public static func shouldRefresh(
        bookLastCheckTime: Int64, now: Date, intervalMinutes: Int
    ) -> Bool {
        let interval = clampInterval(intervalMinutes)
        if bookLastCheckTime <= 0 { return true }
        let sinceMs = now.timeIntervalSince1970 * 1000 - Double(bookLastCheckTime)
        return sinceMs >= Double(interval) * 60_000
    }
}
