import Foundation

/// 一次进度跳转的来源位置（用于拖动进度条后的撤销）。
public struct ReaderProgressSnapshot: Equatable, Sendable {
    public var mode: ReaderProgressMode
    /// 页模式：全书页索引；章模式忽略。
    public var globalPage: Int
    /// 章节索引；页模式也保留，便于跨模式恢复。
    public var chapterIndex: Int

    public init(mode: ReaderProgressMode, globalPage: Int, chapterIndex: Int) {
        self.mode = mode
        self.globalPage = globalPage
        self.chapterIndex = chapterIndex
    }
}

/// 进度跳转撤销缓冲：记录最近一次拖动前的来源位置，消费一次即失效。
/// 纯值类型，UI 只负责在合适时机展示/隐藏撤销入口。
public struct ReaderProgressUndo: Equatable, Sendable {
    public private(set) var pending: ReaderProgressSnapshot?

    public init(pending: ReaderProgressSnapshot? = nil) {
        self.pending = pending
    }

    /// 记录来源位置；后续再次记录会覆盖（只保留最近一次跳转）。
    public mutating func record(_ snapshot: ReaderProgressSnapshot) {
        pending = snapshot
    }

    /// 取出并清空撤销目标；无可撤销时返回 nil。
    public mutating func take() -> ReaderProgressSnapshot? {
        defer { pending = nil }
        return pending
    }

    /// 清除（例如用户手动翻页后，旧跳转不再可撤销）。
    public mutating func clear() {
        pending = nil
    }

    public var canUndo: Bool { pending != nil }
}
