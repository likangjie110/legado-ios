import Testing
@testable import LegadoCore

@Suite("SearchResultAggregator")
struct SearchResultAggregatorTests {

    private func book(
        name: String,
        author: String = "作者A",
        origin: String,
        originName: String? = nil,
        bookUrl: String? = nil,
        kind: String? = nil,
        originOrder: Int64 = 0
    ) -> SearchBook {
        SearchBook(
            bookUrl: bookUrl ?? "\(origin)/\(name)",
            origin: origin,
            originName: originName ?? origin,
            name: name,
            author: author,
            kind: kind,
            originOrder: originOrder
        )
    }

    @Test("同名同作者合并，originCount 正确")
    func mergeSameNameAuthor() {
        let books = [
            book(name: "斗破苍穹", origin: "s1", originName: "源1"),
            book(name: "斗破苍穹", origin: "s2", originName: "源2"),
            book(name: "斗破苍穹", author: "别的作者", origin: "s3", originName: "源3"),
        ]
        let result = SearchResultAggregator.aggregate(books, keyword: "斗破")
        #expect(result.count == 2)
        let main = result.first { $0.author == "作者A" }
        #expect(main?.originCount == 2)
        #expect(main?.sources.map(\.originName).sorted() == ["源1", "源2"])
    }

    @Test("完全匹配优先于包含匹配")
    func exactBeforeContains() {
        let books = [
            book(name: "斗破苍穹续", origin: "s1"),
            book(name: "斗破苍穹", origin: "s2"),
            book(name: "别的书", author: "斗破苍穹", origin: "s3"),
        ]
        let result = SearchResultAggregator.aggregate(books, keyword: "斗破苍穹")
        #expect(result.map(\.name) == ["斗破苍穹", "别的书", "斗破苍穹续"]
            || result.first?.name == "斗破苍穹")
        // exact: name==key or author==key → 前两本都是 exact
        #expect(result[0].name == "斗破苍穹" || result[0].author == "斗破苍穹")
        #expect(result[1].name == "斗破苍穹" || result[1].author == "斗破苍穹")
        #expect(result.last?.name == "斗破苍穹续")
    }

    @Test("同档内按命中源数降序")
    func sortByOriginCount() {
        let books = [
            book(name: "A", origin: "s1"),
            book(name: "B", origin: "s2"),
            book(name: "B", origin: "s3"),
            book(name: "B", origin: "s4"),
            book(name: "A", origin: "s5"),
        ]
        // 全部 contains "X" 不会命中；用空关键词走 other，仍按 originCount
        let result = SearchResultAggregator.aggregate(
            books.map { b in
                var c = b
                // 让它们都 exact：name == key 不成立，改用 contains
                return c
            },
            keyword: "Z" // none match → all other
        )
        // other 桶内 B(3) > A(2)
        #expect(result.first?.name == "B")
        #expect(result.first?.originCount == 3)
        #expect(result.last?.name == "A")
        #expect(result.last?.originCount == 2)
    }

    @Test("标签匹配排在包含之前")
    func kindBeforeContains() {
        let books = [
            book(name: "某某小说", origin: "s1"), // contains
            book(name: "无关", origin: "s2", kind: "玄幻,斗破"), // kind
        ]
        // 改 name 让第一本 contains
        let b1 = book(name: "斗破世界", origin: "s1")
        let b2 = book(name: "无关书名", origin: "s2", kind: "斗破,玄幻")
        let result = SearchResultAggregator.aggregate([b1, b2], keyword: "斗破")
        #expect(result[0].name == "无关书名") // kind
        #expect(result[1].name == "斗破世界") // contains
    }

    @Test("精准搜索丢弃 other")
    func precisionDropsOther() {
        let books = [
            book(name: "斗破苍穹", origin: "s1"),
            book(name: "完全无关", origin: "s2"),
        ]
        let loose = SearchResultAggregator.aggregate(books, keyword: "斗破", precision: false)
        let strict = SearchResultAggregator.aggregate(books, keyword: "斗破", precision: true)
        #expect(loose.count == 2)
        #expect(strict.count == 1)
        #expect(strict[0].name == "斗破苍穹")
    }

    @Test("增量 merge 与全量一致")
    func incrementalMerge() {
        let batch1 = [book(name: "斗破苍穹", origin: "s1")]
        let batch2 = [book(name: "斗破苍穹", origin: "s2"), book(name: "斗破续", origin: "s3")]
        var acc = SearchResultAggregator.aggregate(batch1, keyword: "斗破")
        acc = SearchResultAggregator.merge(existing: acc, newBooks: batch2, keyword: "斗破")
        let full = SearchResultAggregator.aggregate(batch1 + batch2, keyword: "斗破")
        #expect(acc.count == full.count)
        #expect(acc.first(where: { $0.name == "斗破苍穹" })?.originCount == 2)
    }

    @Test("同 bookUrl 去重")
    func dedupeBookUrl() {
        let a = book(name: "书", origin: "s1", bookUrl: "http://x/1")
        let b = book(name: "书", origin: "s1", bookUrl: "http://x/1")
        let result = SearchResultAggregator.aggregate([a, b], keyword: "书")
        #expect(result.count == 1)
        #expect(result[0].originCount == 1)
    }

    @Test("代表项取 originOrder 最小")
    func primaryByOriginOrder() {
        let books = [
            book(name: "书", origin: "s2", originName: "后", originOrder: 10),
            book(name: "书", origin: "s1", originName: "先", originOrder: 1),
        ]
        let result = SearchResultAggregator.aggregate(books, keyword: "书")
        #expect(result[0].primary.originName == "先")
        #expect(result[0].primary.originOrder == 1)
    }
}
