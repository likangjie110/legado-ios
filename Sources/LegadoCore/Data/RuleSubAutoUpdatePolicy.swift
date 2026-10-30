import Foundation

/// 规则订阅自动更新到期策略（纯逻辑）。
public enum RuleSubAutoUpdatePolicy {
    /// 是否到点更新：从未更新（lastUpdateMs <= 0）或距 now 超过 intervalHours 小时。
    public static func shouldUpdate(lastUpdateMs: Int64, now: Date, intervalHours: Int) -> Bool {
        if lastUpdateMs <= 0 { return true }
        let sinceMs = now.timeIntervalSince1970 * 1000 - Double(lastUpdateMs)
        return sinceMs >= Double(intervalHours) * 3600_000
    }
}
