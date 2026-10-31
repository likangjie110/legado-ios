import Foundation

/// 朗读被音频中断（来电、其他 App 抢占音频）后的恢复判定（纯逻辑，App 只做 AVAudioSession 通知接线）。
///
/// 只有三个条件同时满足才自动恢复：中断开始时正在朗读、系统建议恢复（`shouldResume`）、
/// 当前仍停留在中断造成的暂停。用户在中途手动暂停 / 停止会撤销恢复意愿。
public struct TtsAudioInterruptionPolicy: Equatable, Sendable {
    /// 中断开始时是否在朗读：只有这种情况中断结束才可能自动恢复。
    public private(set) var pendingResume = false

    public init() {}

    /// 中断开始；返回调用方是否需要暂停朗读（仅在朗读中时）。
    @discardableResult
    public mutating func interruptionBegan(isPlaying: Bool) -> Bool {
        pendingResume = isPlaying
        return isPlaying
    }

    /// 中断结束；返回是否应恢复朗读，并清空本次中断的恢复意愿（一次中断只恢复一次）。
    public mutating func interruptionEnded(shouldResume: Bool, isPaused: Bool) -> Bool {
        let resume = pendingResume && shouldResume && isPaused
        pendingResume = false
        return resume
    }

    /// 用户手动暂停 / 停止：撤销自动恢复，中断结束不得打断用户操作。
    public mutating func userCancelledResume() {
        pendingResume = false
    }
}
