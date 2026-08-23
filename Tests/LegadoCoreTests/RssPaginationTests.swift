import Foundation
import Testing
@testable import LegadoCore

@Suite("RssPagination")
struct RssPaginationTests {

    @Test("Atom rel=next 提取下一页")
    func atomNext() {
        let xml = #"<feed><atom:link rel="next" href="https://x.com/page2"/><entry><title>t</title></entry></feed>"#
        #expect(RssFetcher.nextPageLink(from: xml) == "https://x.com/page2")
    }

    @Test("RSS link rel=next 提取下一页")
    func rssNext() {
        let xml = #"<rss><channel><link rel="next" href="https://x.com/page2"/><item><title>t</title></item></channel></rss>"#
        #expect(RssFetcher.nextPageLink(from: xml) == "https://x.com/page2")
    }

    @Test("href 在 rel 之前也可提取")
    func hrefBeforeRel() {
        let xml = #"<feed><atom:link href="https://x.com/p2" rel="next"/></feed>"#
        #expect(RssFetcher.nextPageLink(from: xml) == "https://x.com/p2")
    }

    @Test("无下一页返回 nil")
    func noNext() {
        let xml = #"<rss><channel><link>https://x.com/1</link><item>t</item></channel></rss>"#
        #expect(RssFetcher.nextPageLink(from: xml) == nil)
    }
}
