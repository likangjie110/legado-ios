import Foundation

/// 音量键翻页方向。
public enum VolumeTurnDirection: Equatable, Sendable {
    case forward
    case backward
}

/// 音量键翻页 v1 纯逻辑：把离散的音量增减事件映射为翻页方向，带防抖。
///
/// Android 行为：音量 + → 下一页，音量 − → 上一页；长按连翻。
/// iOS v1 只做「单击翻页 + 防抖」；长按连翻与反装方向列 follow-up。
public final class VolumePageTurner {
    /// 音量 + 是否翻向下一页（false = 音量 + 翻上一页，用于反装音量键）。
    public var forwardOnUp = true
    /// 两次有效翻页的最小间隔（秒），吸收系统连续上报的重复音量事件。
    public var debounce: TimeInterval = 0.4
    /// 是否启用（阅读器开关控制，默认关闭）。
    public var isEnabled = false

    private let clock: () -> Date
    private var lastTrigger: Date?

    public init(clock: @escaping () -> Date = { Date() }) {
        self.clock = clock
    }

    /// 记录一次音量事件；达到防抖阈值且启用时返回翻页方向，否则 nil。
    public func onVolumeChange(isUp: Bool) -> VolumeTurnDirection? {
        guard isEnabled else { return nil }
        let now = clock()
        if let last = lastTrigger, now.timeIntervalSince(last) < debounce {
            return nil
        }
        lastTrigger = now
        return (isUp == forwardOnUp) ? .forward : .backward
    }
}
