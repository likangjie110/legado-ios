import Foundation

/// 多书源搜索调度（对齐 Android 书源管理 → 搜索：全部启用书源并发搜索，单源失败不中断）。
///
/// 单个书源可能因 TLS/证书/403/超时等原因失败（尤其导入的书源站），
/// 若只搜第一个书源（原 SearchView 行为），一个坏源会让整个搜索失败。
public enum WebBookSearch {

    /// 单源搜索结果（成功返回 books，失败返回 error）
    public struct SourceResult: Equatable {
        public let sourceName: String
        public let books: [SearchBook]
        public let error: String?
        public init(sourceName: String, books: [SearchBook], error: String? = nil) {
            self.sourceName = sourceName
            self.books = books
            self.error = error
        }
    }

    /// 多源搜索汇总
    public struct Summary: Equatable {
        /// 去重后的成功结果
        public let results: [SearchBook]
        /// 失败的书源（含错误原因）
        public let failures: [SourceResult]
        /// 参与搜索的书源总数
        public let totalSourceCount: Int

        public init(results: [SearchBook], failures: [SourceResult], totalSourceCount: Int) {
            self.results = results
            self.failures = failures
            self.totalSourceCount = totalSourceCount
        }

        /// 成功返回结果（books 非空）的书源数
        public var successSourceCount: Int {
            totalSourceCount - failures.count
        }
    }

    /// 多源并发搜索：有界并发（默认 6，避免同时打爆多个站点触发限流），
    /// 按 bookUrl 去重（保留首个命中），单源失败记入 failures 不中断整体。
    public static func searchAll(
        sources: [BookSource],
        key: String,
        concurrency: Int = 6,
        context: WebBook.Context = .init()
    ) async -> Summary {
        guard !sources.isEmpty else {
            return Summary(results: [], failures: [], totalSourceCount: 0)
        }
        let limit = max(1, min(concurrency, sources.count))
        var results: [SearchBook] = []
        var failures: [SourceResult] = []
        var seen = Set<String>()

        await withTaskGroup(of: SourceResult.self) { group in
            var iterator = sources.makeIterator()
            for _ in 0..<limit {
                if let source = iterator.next() {
                    group.addTask {
                        await searchOne(source, key: key, context: context)
                    }
                }
            }
            while let r = await group.next() {
                if let error = r.error {
                    failures.append(r)
                }
                for book in r.books where seen.insert(book.bookUrl).inserted {
                    results.append(book)
                }
                if let source = iterator.next() {
                    group.addTask {
                        await searchOne(source, key: key, context: context)
                    }
                }
            }
        }
        return Summary(results: results, failures: failures, totalSourceCount: sources.count)
    }

    /// 多源搜索流：每完成一个源 yield 一次 `SourceResult`（增量），全部完成或任务取消时 finish()。
    /// 与 `searchAll`（聚合式）的区别：UI 可逐源追加结果，无需等慢源完成。
    /// 取消传播：迭代任务被取消 → 迭代器 `next()` 返回 nil → for-await 正常结束 →
    /// `onTermination` 触发 → 内部 Task 取消 → 进行中的子搜索被取消。
    public static func searchStream(
        sources: [BookSource],
        key: String,
        concurrency: Int = 6,
        context: WebBook.Context = .init()
    ) async -> AsyncStream<SourceResult> {
        AsyncStream { continuation in
            let task = Task {
                guard !sources.isEmpty else {
                    continuation.finish()
                    return
                }
                let limit = max(1, min(concurrency, sources.count))
                await withTaskGroup(of: SourceResult.self) { group in
                    var iterator = sources.makeIterator()
                    for _ in 0..<limit {
                        if let source = iterator.next() {
                            group.addTask {
                                await searchOne(source, key: key, context: context)
                            }
                        }
                    }
                    while let r = await group.next() {
                        if Task.isCancelled { break }
                        continuation.yield(r)
                        if let source = iterator.next() {
                            group.addTask {
                                await searchOne(source, key: key, context: context)
                            }
                        }
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    // MARK: - 私有

    private static func searchOne(
        _ source: BookSource,
        key: String,
        context: WebBook.Context
    ) async -> SourceResult {
        do {
            let books = try await WebBook.searchBookAwait(bookSource: source, key: key, context: context)
            return SourceResult(sourceName: source.bookSourceName, books: books)
        } catch {
            return SourceResult(sourceName: source.bookSourceName, books: [], error: error.localizedDescription)
        }
    }
}
