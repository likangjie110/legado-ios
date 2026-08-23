import Foundation

/// 书源检测配置（对齐 Android `CheckSource` 各开关；默认超时 180s，检测词「我的」）。
public struct CheckSourceConfig: Equatable {
    public var timeout: TimeInterval
    public var keyword: String
    public var checkDomain: Bool
    public var checkSearch: Bool
    public var checkDiscovery: Bool
    public var checkInfo: Bool
    public var checkToc: Bool
    public var checkContent: Bool

    public init(
        timeout: TimeInterval = 180,
        keyword: String = "我的",
        checkDomain: Bool = false,
        checkSearch: Bool = true,
        checkDiscovery: Bool = true,
        checkInfo: Bool = true,
        checkToc: Bool = true,
        checkContent: Bool = true
    ) {
        self.timeout = timeout
        self.keyword = keyword
        self.checkDomain = checkDomain
        self.checkSearch = checkSearch
        self.checkDiscovery = checkDiscovery
        self.checkInfo = checkInfo
        self.checkToc = checkToc
        self.checkContent = checkContent
    }
}

/// 单个书源检测结果。
public struct CheckSourceResult: Equatable {
    public let sourceUrl: String
    public let sourceName: String
    /// 全部校验项通过
    public let success: Bool
    /// 汇总消息（成功/失效项）
    public let message: String
    /// 失效分组名（搜索失效/发现失效/目录失效等）
    public let invalidGroups: [String]
    /// 连接耗时（毫秒）
    public let respondTime: Int64

    public init(sourceUrl: String, sourceName: String, success: Bool,
                message: String, invalidGroups: [String], respondTime: Int64) {
        self.sourceUrl = sourceUrl
        self.sourceName = sourceName
        self.success = success
        self.message = message
        self.invalidGroups = invalidGroups
        self.respondTime = respondTime
    }
}

public enum CheckSourceError: Error {
    case timeout
}

/// 书源检测（移植 Android `CheckSourceService.doCheckSource`）：
/// 按配置依次校验 搜索 → 发现 → 详情 → 目录 → 正文，任一步超时/失败计入失效分组。
///
/// v1 边界：
/// - 域名可达性：仅校验源地址为 http(s)（iOS 无 Android Socket 直连探测，网络错误由后续请求体现）
/// - 发现：直接用 `exploreUrl` 拉第一页（Android 的 exploreKinds 自定义控件解析未移植）
public enum CheckSource {

    /// 检测单个书源。
    public static func check(
        source: BookSource,
        config: CheckSourceConfig = .init(),
        context: WebBook.Context = .init()
    ) async -> CheckSourceResult {
        let started = Date()
        var invalid: [String] = []

        if config.checkDomain {
            let url = source.bookSourceUrl.lowercased()
            if !url.hasPrefix("http://") && !url.hasPrefix("https://") {
                invalid.append("源地址不是http链接")
            }
        }

        if config.checkSearch {
            if source.searchUrl == nil || source.searchUrl!.isEmpty {
                invalid.append("搜索链接规则为空")
            } else {
                do {
                    let books = try await withTimeout(config.timeout) {
                        try await WebBook.searchBookAwait(
                            bookSource: source, key: config.keyword, context: context)
                    }
                    if books.isEmpty {
                        invalid.append("搜索失效")
                    } else {
                        invalid.append(contentsOf: await checkBook(
                            books[0].toBook(), source: source, prefix: "搜索",
                            config: config, context: context))
                    }
                } catch {
                    invalid.append(error is CheckSourceError ? "校验超时" : "网站失效")
                }
            }
        }

        if config.checkDiscovery, let exploreUrl = source.exploreUrl, !exploreUrl.isEmpty {
            do {
                let books = try await withTimeout(config.timeout) {
                    try await WebBook.exploreBookAwait(
                        bookSource: source, url: exploreUrl, context: context)
                }
                if books.isEmpty {
                    invalid.append("发现失效")
                } else {
                    invalid.append(contentsOf: await checkBook(
                        books[0].toBook(), source: source, prefix: "发现",
                        config: config, context: context))
                }
            } catch {
                invalid.append(error is CheckSourceError ? "校验超时" : "网站失效")
            }
        }

        let respondTime = Int64(Date().timeIntervalSince(started) * 1000)
        let success = invalid.isEmpty
        return CheckSourceResult(
            sourceUrl: source.bookSourceUrl,
            sourceName: source.bookSourceName,
            success: success,
            message: success ? "校验成功" : "失效：\(invalid.joined(separator: "、"))",
            invalidGroups: invalid,
            respondTime: respondTime
        )
    }

    /// 详情 → 目录（前 2 章）→ 正文（第一章）链路校验。
    private static func checkBook(
        _ book: Book, source: BookSource, prefix: String,
        config: CheckSourceConfig, context: WebBook.Context
    ) async -> [String] {
        guard config.checkInfo else { return [] }
        var invalid: [String] = []
        do {
            var b = book
            if b.tocUrl.isEmpty {
                b = try await withTimeout(config.timeout) {
                    try await WebBook.getBookInfoAwait(bookSource: source, book: b, context: context)
                }
            }
            guard config.checkToc else { return invalid }
            let chapters = try await withTimeout(config.timeout) {
                try await WebBook.getChapterListAwait(bookSource: source, book: b, context: context)
            }
            guard let first = chapters.first else {
                invalid.append("\(prefix)目录失效")
                return invalid
            }
            if config.checkContent {
                _ = try await withTimeout(config.timeout) {
                    try await WebBook.getContentAwait(
                        bookSource: source, book: b, chapter: first, context: context)
                }
            }
        } catch {
            invalid.append(error is CheckSourceError ? "\(prefix)校验超时" : "\(prefix)目录/正文失效")
        }
        return invalid
    }

    /// 超时包装：超时抛出 `CheckSourceError.timeout` 并取消执行中的任务。
    private static func withTimeout<T>(_ seconds: TimeInterval,
                                       _ op: @escaping () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await op() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(max(seconds, 0.1) * 1_000_000_000))
                throw CheckSourceError.timeout
            }
            let result = try await group.next()!
            group.cancelAll()
            return result
        }
    }
}

extension SearchBook {
    /// SearchBook → Book（加入书架/阅读/检测共用，等价 Android `toBook()`）。
    public func toBook() -> Book {
        var b = Book()
        b.bookUrl = bookUrl
        b.name = name
        b.author = author
        b.kind = kind
        b.coverUrl = coverUrl
        b.intro = intro
        b.wordCount = wordCount
        b.latestChapterTitle = latestChapterTitle
        b.origin = origin
        b.originName = originName
        b.type = type
        b.tocUrl = tocUrl.isEmpty ? bookUrl : tocUrl
        return b
    }
}
