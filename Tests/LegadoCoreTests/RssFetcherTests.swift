import Foundation
import Testing

@testable import LegadoCore

/// RSS 解析（RSS 2.0 / Atom 标准格式）
struct RssFetcherTests {

    private let rss2 = """
        <?xml version="1.0"?>
        <rss version="2.0"><channel><title>测试源</title>
          <item><title>第一篇文章</title><link>https://a.com/1</link>
            <description>简介 &amp; 一</description><pubDate>Mon, 01 Jan 2024 08:00:00 GMT</pubDate></item>
          <item><title>第二篇文章</title><link>https://a.com/2</link>
            <description>简介二</description></item>
          <item><title></title><link></link><description>缺标题缺链接</description></item>
        </channel></rss>
        """

    private let atom = """
        <?xml version="1.0"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <entry><title>原子文章</title><link href="https://b.com/1"/><published>2024-01-02T10:00:00Z</published></entry>
          <entry><title>第二篇</title><link href="https://b.com/2"/></entry>
        </feed>
        """

    @Test func parseRss2() {
        let articles = RssFetcher.parse(rss2, origin: "https://a.com/feed")
        #expect(articles.count == 2)  // 缺标题缺链接的被过滤
        #expect(articles[0].title == "第一篇文章")
        #expect(articles[0].link == "https://a.com/1")
        #expect(articles[0].description == "简介 & 一")  // HTML 实体解码
        #expect(articles[0].pubDate == "Mon, 01 Jan 2024 08:00:00 GMT")
        #expect(articles[0].origin == "https://a.com/feed")
        #expect(articles[0].order == 0)
    }

    @Test func parseAtom() {
        let articles = RssFetcher.parse(atom, origin: "https://b.com/feed")
        #expect(articles.count == 2)
        #expect(articles[0].title == "原子文章")
        #expect(articles[0].link == "https://b.com/1")  // href 属性
        #expect(articles[0].pubDate == "2024-01-02T10:00:00Z")
    }

    @Test func parseInvalid() {
        #expect(RssFetcher.parse("not xml at all", origin: "https://x.com").isEmpty)
    }

    @Test func parseCDATA() {
        // BBC 等源标题用 CDATA 包裹
        let rss = """
            <rss version="2.0"><channel>
              <item><title><![CDATA[新闻标题 & 更多]]></title><link>https://a.com/1</link></item>
            </channel></rss>
            """
        let articles = RssFetcher.parse(rss, origin: "https://a.com/feed")
        #expect(articles.count == 1)
        #expect(articles[0].title == "新闻标题 & 更多")
        #expect(articles[0].link == "https://a.com/1")
    }

    @Test func parseCoverImage() {
        // 封面来源：Media RSS 缩略图 / description 内嵌 <img>；音频 enclosure 不能当封面
        let rss = """
            <rss version="2.0" xmlns:media="http://search.yahoo.com/mrss/"><channel>
              <item><title>缩略图</title><link>https://a.com/1</link>
                <media:thumbnail url="https://a.com/thumb.jpg"/></item>
              <item><title>内嵌图</title><link>https://a.com/2</link>
                <description><![CDATA[<p><img src="https://a.com/inline.png">正文</p>]]></description></item>
              <item><title>音频附件</title><link>https://a.com/3</link>
                <enclosure url="https://a.com/audio.mp3" type="audio/mpeg"/></item>
            </channel></rss>
            """
        let articles = RssFetcher.parse(rss, origin: "https://a.com/feed")
        #expect(articles.count == 3)
        #expect(articles[0].image == "https://a.com/thumb.jpg")
        #expect(articles[1].image == "https://a.com/inline.png")
        #expect(articles[2].image == nil)
    }
}
