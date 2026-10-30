import Foundation

/// 滚动续读的章节身份与请求代次。预取只追加数据，可见章节由视口单独选择。
public struct ReaderChapterFeed {
    public struct ChapterID: Hashable, Sendable {
        public let index: Int
        public let url: String

        public init(index: Int, url: String) {
            self.index = index
            self.url = url
        }
    }

    public struct Entry: Identifiable, Equatable, Sendable {
        public let id: ChapterID
        public let text: String

        public init(id: ChapterID, text: String) {
            self.id = id
            self.text = text
        }
    }

    public struct Request: Equatable, Sendable {
        public let id: UUID
        public let generation: UUID
        public let anchor: ChapterID
        public let target: ChapterID
    }

    /// 命名坐标空间中的章区间；不依赖 SwiftUI/CoreGraphics，便于重放滚动时序。
    public struct Frame {
        public let chapter: ChapterID
        public let minY: Double
        public let maxY: Double

        public init(chapter: ChapterID, minY: Double, maxY: Double) {
            self.chapter = chapter
            self.minY = minY
            self.maxY = maxY
        }
    }

    public private(set) var generation = UUID()
    public private(set) var entries: [Entry] = []
    public private(set) var request: Request?
    private var visibleID: ChapterID?

    public init() {}

    public var isLoading: Bool { request != nil }
    public var visibleChapter: Entry? { entries.first { $0.id == visibleID } }

    /// 切章、同章重载、离开都开启新代次；返回相同 index/url 也不能复活旧请求。
    public mutating func reset(to entry: Entry? = nil) {
        generation = UUID()
        entries = entry.map { [$0] } ?? []
        visibleID = entry?.id
        request = nil
    }

    /// 仅预取尾章的紧邻下一章；可见章可能仍在 feed 前部。
    public mutating func beginAppend(_ target: ChapterID) -> Request? {
        guard request == nil, let anchor = entries.last?.id,
              target.index == anchor.index + 1,
              !entries.contains(where: { $0.id == target }) else { return nil }
        let token = Request(id: UUID(), generation: generation, anchor: anchor, target: target)
        request = token
        return token
    }

    /// 成功与失败均只能结束自己的 loading；迟到任务不影响新代次或新请求。
    @discardableResult
    public mutating func completeAppend(_ token: Request, text: String?) -> Bool {
        guard request == token, token.generation == generation,
              entries.last?.id == token.anchor else { return false }
        request = nil
        if let text {
            entries.append(Entry(id: token.target, text: text))
        }
        return true
    }

    /// 返回新可见章，调用方一次性同步正文、章节索引与进度；重复/旧视口回调不产生变更。
    @discardableResult
    public mutating func selectVisible(_ chapter: ChapterID, generation: UUID) -> Entry? {
        guard generation == self.generation, visibleID != chapter,
              let entry = entries.first(where: { $0.id == chapter }) else { return nil }
        visibleID = chapter
        return entry
    }

    /// 选视口最上方仍可见的章节；追加或离屏预布局不会抢占当前章。
    public static func chapterAtViewport(_ frames: [Frame], height: Double) -> ChapterID? {
        guard height.isFinite, height > 0 else { return nil }
        return frames.filter {
            $0.minY.isFinite && $0.maxY.isFinite && $0.maxY > $0.minY &&
            $0.maxY > 0 && $0.minY < height
        }.min { $0.minY < $1.minY }?.chapter
    }
}
