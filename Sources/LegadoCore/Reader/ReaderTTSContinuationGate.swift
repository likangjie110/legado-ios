import Foundation

/// 自然完章后的异步续读许可。idle 本身不能代表许可，必须仍属于原朗读会话与章节。
public struct ReaderTTSContinuationGate {
    public struct Request: Equatable, Sendable {
        public let id: UUID
        public let sessionID: UUID
        public let chapter: ReaderChapterFeed.ChapterID
        public let target: ReaderChapterFeed.ChapterID
    }

    public private(set) var request: Request?

    public init() {}

    @discardableResult
    public mutating func begin(completedSessionID: UUID, sessionID: UUID,
                               chapter: ReaderChapterFeed.ChapterID,
                               target: ReaderChapterFeed.ChapterID) -> Request? {
        // 完成事件可能排队后才投递；不能把 stop/new start 之后的 session 当成完成者。
        guard completedSessionID == sessionID else { return nil }
        let token = Request(id: UUID(), sessionID: sessionID, chapter: chapter, target: target)
        request = token
        return token
    }

    public func accepts(_ token: Request, sessionID: UUID,
                        chapter: ReaderChapterFeed.ChapterID?, isVisible: Bool) -> Bool {
        isVisible && request == token && token.sessionID == sessionID && token.chapter == chapter
    }

    /// 旧任务的 defer 不能清除新续章请求。
    @discardableResult
    public mutating func finish(_ token: Request) -> Bool {
        guard request == token else { return false }
        request = nil
        return true
    }

    public mutating func invalidate() {
        request = nil
    }
}
