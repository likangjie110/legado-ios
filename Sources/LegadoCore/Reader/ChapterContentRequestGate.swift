import Foundation

/// 阅读器正文请求身份门：只有「最新一次请求 + 仍对应当前章节」的响应允许回写。
///
/// 慢网络请求返回时，章节可能已经切换或同章被重载（替换净化开关等）；
/// 调用方在 `begin` 后拿到 token，回写前用 `accepts` 校验，避免旧正文覆盖新章。
public struct ChapterContentRequestGate {
    public struct Token: Equatable {
        public let id: UUID
        public let chapterIndex: Int
        public let chapterURL: String

        public init(chapterIndex: Int, chapterURL: String) {
            self.id = UUID()
            self.chapterIndex = chapterIndex
            self.chapterURL = chapterURL
        }
    }

    private var current: Token?

    public init() {}

    /// 开始一次正文请求，并使此前未完成的请求全部失效。
    @discardableResult
    public mutating func begin(chapterIndex: Int, chapterURL: String) -> Token {
        let token = Token(chapterIndex: chapterIndex, chapterURL: chapterURL)
        current = token
        return token
    }

    /// 使在途请求全部失效（切章/重载前调用）。
    public mutating func invalidate() {
        current = nil
    }

    /// 响应是否仍属于当前请求与当前章节。
    public func accepts(_ token: Token, currentIndex: Int, currentURL: String?) -> Bool {
        guard let current else { return false }
        return current == token && token.chapterIndex == currentIndex && token.chapterURL == currentURL
    }
}
