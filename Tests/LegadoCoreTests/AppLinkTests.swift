import Testing
import Foundation
@testable import LegadoCore

/// Widget 深链：含 `&`/`=`/空格 的 bookUrl 必须原样往返（不被查询参数分隔符截断）
struct AppLinkTests {

    @Test func readBookRoundTripsURLWithAmpersand() {
        let bookUrl = "https://example.com/book?id=1&name=完美世界&from=widget"
        let link = AppLink.readBook(bookUrl: bookUrl)
        #expect(link.scheme == "legado")
        #expect(link.host == "read")
        #expect(AppLink.queryValue("url", in: link) == bookUrl)
    }

    @Test func readBookRoundTripsReservedCharacters() {
        let bookUrl = "https://example.com/a b+c%2Fd?x=1&y=2#frag"
        let link = AppLink.readBook(bookUrl: bookUrl)
        #expect(AppLink.queryValue("url", in: link) == bookUrl)
    }

    @Test func queryValueReturnsNilForMissingItem() {
        let link = URL(string: "legado://read?other=1")!
        #expect(AppLink.queryValue("url", in: link) == nil)
    }
}
