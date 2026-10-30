import Foundation
import Testing
@testable import LegadoCore

@Suite("ExploreKinds")
struct ExploreKindsTests {

    @Test("JSON 数组解码为控件模型")
    func jsonArray() {
        let json = #"[{"title":"分类1","url":"https://x.com/1"},{"title":"搜索","type":"text","default":"", "url":"https://x.com/s?q={{key}}"}]"#
        let kinds = ExploreKindsParser.parse(json)
        #expect(kinds.count == 2)
        #expect(kinds[0].title == "分类1")
        #expect(kinds[0].url == "https://x.com/1")
        #expect(kinds[0].type == ExploreKind.TypeConst.url)
        #expect(kinds[1].type == ExploreKind.TypeConst.text)
    }

    @Test("换行 title::url 列表")
    func newlineList() {
        let kinds = ExploreKindsParser.parse("分类1::https://x.com/1\n分类2::https://x.com/2")
        #expect(kinds.count == 2)
        #expect(kinds[0].title == "分类1")
        #expect(kinds[0].url == "https://x.com/1")
    }

    @Test("&& 分隔")
    func ampersand() {
        let kinds = ExploreKindsParser.parse("分类1::https://x.com/1&&分类2::https://x.com/2")
        #expect(kinds.count == 2)
        #expect(kinds[1].title == "分类2")
    }

    @Test("单个 URL（非数组非列表）返回空")
    func singleUrl() {
        #expect(ExploreKindsParser.parse("https://x.com") == [])
        #expect(ExploreKindsParser.parse("") == [])
    }

    @Test("@js: 求值出 JSON 数组并解析（无网络）")
    func jsResolvesJson() {
        var source = BookSource(bookSourceUrl: "https://x.com", bookSourceName: "X")
        source.exploreUrl = #"@js:'[{"title":"A","url":"https://x.com/1"}]'"#
        let context = WebBook.Context(client: HttpClient())
        let kinds = ExploreKindResolver.resolve(exploreUrl: source.exploreUrl, bookSource: source, context: context)
        #expect(kinds.count == 1)
        #expect(kinds[0].title == "A")
        #expect(kinds[0].url == "https://x.com/1")
    }

    @Test("非 JS exploreUrl 直接解析")
    func nonJs() {
        var source = BookSource(bookSourceUrl: "https://x.com", bookSourceName: "X")
        source.exploreUrl = "分类1::https://x.com/1\n分类2::https://x.com/2"
        let context = WebBook.Context(client: HttpClient())
        let kinds = ExploreKindResolver.resolve(exploreUrl: source.exploreUrl, bookSource: source, context: context)
        #expect(kinds.count == 2)
    }

    @Test("URL 模板占位符替换")
    func urlBuilderSubstitute() {
        let url = ExploreUrlBuilder.build(
            template: "https://x.com/s?q={{keyword}}&type={{type}}",
            values: ["keyword": "abc", "type": "novel"])
        #expect(url == "https://x.com/s?q=abc&type=novel")
    }

    @Test("URL 模板未替换占位符置空")
    func urlBuilderMissingCleared() {
        let url = ExploreUrlBuilder.build(
            template: "https://x.com/s?q={{keyword}}&x=1",
            values: [:])
        #expect(url == "https://x.com/s?q=&x=1")
    }
}
