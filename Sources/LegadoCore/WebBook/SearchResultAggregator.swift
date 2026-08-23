import Foundation

/// 聚合后的搜索结果：同名同作者合并，徽标显示命中源数。
/// 对齐 Android `SearchModel.mergeItems` + `SearchBook.origins`。
public struct AggregatedSearchBook: Equatable, Identifiable {
    /// 代表项（首个命中源，用于默认打开/加入书架）
    public var primary: SearchBook
    /// 所有同源候选（含 primary），按 originOrder 升序（越小越靠前）
    public var sources: [SearchBook]

    public var id: String { Self.groupKey(name: primary.name, author: primary.author) }
    public var originCount: Int { sources.count }
    public var name: String { primary.name }
    public var author: String { primary.author }
    public var type: Int64 { primary.type }

    public init(primary: SearchBook, sources: [SearchBook]) {
        self.primary = primary
        self.sources = sources
    }

    public static func groupKey(name: String, author: String) -> String {
        "\(name)|\(author)"
    }
}

/// 搜索结果聚合与排序（纯函数，可单测）。
public enum SearchResultAggregator {
    /// 匹配优先级（数值越小越靠前）。
    public enum Rank: Int, Comparable, Sendable {
        /// 书名或作者与关键词完全相等
        case exact = 0
        /// 标签/分类包含关键词
        case kind = 1
        /// 书名或作者包含关键词
        case contains = 2
        /// 其它（非精准搜索时保留）
        case other = 3

        public static func < (lhs: Rank, rhs: Rank) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// 将扁平搜索结果按「书名+作者」合并，并按 Android 规则排序。
    /// - Parameters:
    ///   - books: 原始结果（可含重复书名）
    ///   - keyword: 搜索关键词
    ///   - precision: 为 true 时丢弃 `other` 档（精准搜索）
    public static func aggregate(
        _ books: [SearchBook],
        keyword: String,
        precision: Bool = false
    ) -> [AggregatedSearchBook] {
        let key = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !books.isEmpty else { return [] }

        // 1) 按 name|author 分组，合并 origins
        var groups: [String: [SearchBook]] = [:]
        var order: [String] = []
        for book in books {
            let gk = AggregatedSearchBook.groupKey(name: book.name, author: book.author)
            if groups[gk] == nil {
                order.append(gk)
                groups[gk] = [book]
            } else if let list = groups[gk], !list.contains(where: { $0.origin == book.origin && $0.bookUrl == book.bookUrl }) {
                // 同 origin 不同 bookUrl 也保留（不同链接）；同 origin+url 去重
                if !list.contains(where: { $0.bookUrl == book.bookUrl }) {
                    groups[gk]?.append(book)
                }
            }
        }

        // 2) 构建聚合项，代表项取 originOrder 最小（书源权重高）
        let items: [AggregatedSearchBook] = order.compactMap { gk in
            guard var list = groups[gk], !list.isEmpty else { return nil }
            list.sort { $0.originOrder < $1.originOrder }
            return AggregatedSearchBook(primary: list[0], sources: list)
        }

        // 3) 分桶 + 桶内按命中源数降序
        var equal: [AggregatedSearchBook] = []
        var kind: [AggregatedSearchBook] = []
        var contains: [AggregatedSearchBook] = []
        var other: [AggregatedSearchBook] = []

        for item in items {
            switch rank(item.primary, keyword: key) {
            case .exact: equal.append(item)
            case .kind: kind.append(item)
            case .contains: contains.append(item)
            case .other:
                if !precision { other.append(item) }
            }
        }

        func byOriginCount(_ a: AggregatedSearchBook, _ b: AggregatedSearchBook) -> Bool {
            if a.originCount != b.originCount { return a.originCount > b.originCount }
            return a.primary.originOrder < b.primary.originOrder
        }

        equal.sort(by: byOriginCount)
        kind.sort(by: byOriginCount)
        contains.sort(by: byOriginCount)
        other.sort(by: byOriginCount)

        return equal + kind + contains + other
    }

    /// 向已有聚合列表增量合并一批新结果（搜索流式追加用）。
    public static func merge(
        existing: [AggregatedSearchBook],
        newBooks: [SearchBook],
        keyword: String,
        precision: Bool = false
    ) -> [AggregatedSearchBook] {
        // 展开再全量重聚，保证排序与去重一致（结果规模通常 < 数百）
        var flat: [SearchBook] = []
        for item in existing {
            flat.append(contentsOf: item.sources)
        }
        flat.append(contentsOf: newBooks)
        return aggregate(flat, keyword: keyword, precision: precision)
    }

    public static func rank(_ book: SearchBook, keyword: String) -> Rank {
        let key = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return .other }
        if book.name == key || book.author == key { return .exact }
        if let kind = book.kind, kind.contains(key) { return .kind }
        if book.name.contains(key) || book.author.contains(key) { return .contains }
        return .other
    }
}
