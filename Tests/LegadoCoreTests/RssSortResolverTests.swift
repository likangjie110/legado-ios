import Testing
import Foundation
@testable import LegadoCore

/// RSS 排序分类解析（RssSortResolver）
struct RssSortResolverTests {

    @Test func emptySortUrlUsesSourceUrl() {
        let cats = RssSortResolver.resolve(sortUrl: nil, sourceUrl: "https://a.com/feed")
        #expect(cats.count == 1)
        #expect(cats[0].name == "全部")
        #expect(cats[0].url == "https://a.com/feed")
    }

    @Test func jsonObjectProducesMultipleCategories() {
        let sortUrl = #"{"科技":"https://a.com/tech","新闻":"https://a.com/news","娱乐":"https://a.com/ent"}"#
        let cats = RssSortResolver.resolve(sortUrl: sortUrl, sourceUrl: "https://a.com/feed")
        #expect(cats.count == 3)
        #expect(cats.contains { $0.name == "科技" && $0.url == "https://a.com/tech" })
        #expect(cats.contains { $0.name == "新闻" && $0.url == "https://a.com/news" })
        #expect(cats.contains { $0.name == "娱乐" })
    }

    @Test func singleUrlSortBecomesOneCategory() {
        let cats = RssSortResolver.resolve(sortUrl: "https://a.com/list", sourceUrl: "https://a.com/feed")
        #expect(cats.count == 1)
        #expect(cats[0].name == "全部")
        #expect(cats[0].url == "https://a.com/list")
    }

    @Test func jsonEmptyValueSkipped() {
        let sortUrl = #"{"有值":"https://a.com/1","空值":""}"#
        let cats = RssSortResolver.resolve(sortUrl: sortUrl, sourceUrl: "https://a.com/feed")
        #expect(cats.count == 1)
        #expect(cats[0].name == "有值")
    }
}
