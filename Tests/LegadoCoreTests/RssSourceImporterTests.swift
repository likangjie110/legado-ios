import Testing
import Foundation
@testable import LegadoCore

/// RSS 源 JSON 解析（数组/单个对象）
struct RssSourceImporterTests {

    @Test func parseArray() {
        let json = """
        [{"sourceUrl":"https://a.com/feed.xml","sourceName":"源A","enabled":true},
         {"sourceUrl":"https://b.com/feed.xml","sourceName":"源B"}]
        """
        let sources = RssSourceImporter.parse(json)
        #expect(sources.count == 2)
        #expect(sources[0].sourceName == "源A")
        #expect(sources[1].sourceUrl == "https://b.com/feed.xml")
    }

    @Test func parseSingle() {
        let json = #"{"sourceUrl":"https://a.com/feed.xml","sourceName":"源A"}"#
        let sources = RssSourceImporter.parse(json)
        #expect(sources.count == 1)
        #expect(sources[0].sourceName == "源A")
    }

    @Test func parseInvalid() {
        #expect(RssSourceImporter.parse("not json").isEmpty)
        #expect(RssSourceImporter.parse(#"[{"sourceName":"缺地址"}]"#).isEmpty)
    }
}
