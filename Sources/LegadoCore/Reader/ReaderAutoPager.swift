import Foundation

/// 自动翻页配置与判定（纯逻辑，可单测）。
/// 对齐 Android `AutoPager` 的 v1：定时翻下一页/下一章，可暂停。
public enum ReaderAutoPager {
    public static let defaultIntervalSeconds: Double = 8
    public static let minIntervalSeconds: Double = 3
    public static let maxIntervalSeconds: Double = 60

    /// 预设档位（秒）。
    public static let presets: [Double] = [5, 8, 12, 20, 30]

    public static func clampInterval(_ seconds: Double) -> Double {
        min(max(seconds, minIntervalSeconds), maxIntervalSeconds)
    }

    /// 是否到点应翻页：`now - lastFire >= interval`。
    public static func shouldTurn(
        now: Date,
        lastFire: Date?,
        intervalSeconds: Double,
        isRunning: Bool,
        isPaused: Bool
    ) -> Bool {
        guard isRunning, !isPaused else { return false }
        let interval = clampInterval(intervalSeconds)
        guard let lastFire else { return true }
        return now.timeIntervalSince(lastFire) + 1e-9 >= interval
    }

    /// 下一次应翻页的时刻。
    public static func nextFireDate(
        lastFire: Date,
        intervalSeconds: Double
    ) -> Date {
        lastFire.addingTimeInterval(clampInterval(intervalSeconds))
    }
}
